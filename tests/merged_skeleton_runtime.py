"""Verify AP merged poses through the published Launcher and the native AP compute shader."""
import argparse
import json
import os
from pathlib import Path
import re
import runpy
import struct
import sys

from core_runtime import ROOT, export_mod, raw, skin_dispatches, start


def draw_numbers(client, **kwargs):
    return [int(i) for i in re.findall(r"^#(\d+)\s", client.call("apmi_list_draws", **kwargs), re.M)]


def write_mod(path, ib_hash, blend_hashes, loyaltools):
    rest, _, _ = export_mod(path, {"ib_hash": ib_hash}, 65, False, "DrawIndexedInstanced")
    blend = path / "Meshes" / f"{ib_hash}-3-0-Blend.buf"
    blend.write_bytes(struct.pack("<4f4I", 0.5, 0.5, 0, 0, 0, 3, 0, 0) * len(rest))
    config = runpy.run_path(str(loyaltools / "common/apmi_merged_skeleton.py"))["runtime_config"]
    profile = dict(bone_count=4, matches={"0": {"1": [(0, 0)]}, "1": {"0": [(0, 0)]}},
                   components={str(i): dict(component_id=i, vg_offset=2*i, vg_count=2,
                                            position_bytes=120, blend_bytes=12) for i in range(2)})
    data, pose_bytes = config(profile, {0: 3})
    (path / "Meshes/Skeleton.buf").write_bytes(data)
    ini = path / "mod.ini"
    text = ini.read_text().replace("version = 0.22", "version = 0.23")
    text = text.replace(r"$\APMIv1\gpu_posed = 1",
                        r"$\APMIv1\gpu_posed = 1" "\n" r"    $\APMIv1\merged_skeleton = 1"
                        "\n    run = CommandList_MergedSkeleton_Connect")
    text = text.replace("$mod_enabled = 1", "$mod_enabled = 1\n    run = CommandList_MergedSkeleton_Connect\n"
                        r"    run = CommandList\APMIv1\MergedSkeleton_Initialize")
    assert "version = 0.23" in text and r"$\APMIv1\merged_skeleton = 1" in text, text
    text += rf"""

[CommandList_MergedSkeleton_Connect]
Resource\APMIv1\Input_SkeletonConfig = ref ResourceSkeletonConfig
Resource\APMIv1\Input_SkeletonPoses = ref ResourceSkeletonPoses
Resource\APMIv1\Input_MergedSkeleton = ref ResourceMergedSkeleton
Resource\APMIv1\Input_PreviousMergedSkeleton = ref ResourcePreviousMergedSkeleton

[ResourceSkeletonConfig]
type = ByteAddressBuffer
filename = Meshes\Skeleton.buf

[ResourceSkeletonPoses]
type = RWByteAddressBuffer
bind_flags = shader_resource unordered_access
byte_width = {pose_bytes}

[ResourceMergedSkeleton]
type = RWStructuredBuffer
bind_flags = shader_resource unordered_access
stride = 64
array = 4

[ResourcePreviousMergedSkeleton]
type = RWStructuredBuffer
bind_flags = shader_resource unordered_access
stride = 64
array = 4
"""
    for number, signature in enumerate(blend_hashes):
        text += rf"""

[TextureOverride_Bones_Component{number}]
hash = {signature}
if $mod_enabled && $\APMIv1\bone_source == 2
    $\APMIv1\skeleton_component_id = {number}
    run = CommandList_MergedSkeleton_Connect
    run = CommandList\APMIv1\MergedSkeleton_Capture
endif
"""
    ini.write_text(text)
    return rest


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--launcher", required=True, type=Path)
    parser.add_argument("--loyaltools", required=True, type=Path)
    parser.add_argument("--native-shader", required=True, type=Path)
    args = parser.parse_args()

    os.environ["APMI_TEST_RUNTIME"] = str(ROOT)
    sys.path.insert(0, str(args.launcher / "tests"))
    import integration as fixture
    from mcp_integration import McpClient, mcp_case

    fixture.compile_fixtures()
    report = {"core": "0.2.3", "scenarios": []}
    try:
        _, _, _, client = start(fixture, mcp_case, McpClient, args.native_shader, "merged-native",
                                 instanced=True, merged=1)
        try:
            client.call("apmi_capture_frame", contents="buffers")
            dispatches = skin_dispatches(client, "game")
            assert len(dispatches) == 4, dispatches
            hashes = [client.call("apmi_get_draw", draw=i)["textures"]["cs-t1"].split()[0] for i in dispatches]
            assert hashes[0] == hashes[1] and hashes[2] == hashes[3] and hashes[0] != hashes[2], hashes
            first = draw_numbers(client, origin="game", call="DrawIndexedInstanced")[0]
            draw = client.call("apmi_get_draw", draw=first)
            vs = draw["shaders"]["vs"]
            ib = draw["ib"]["hash"]
        finally:
            client.close()

        mod = fixture.RUN / "merged-mod"
        rest = write_mod(mod, ib, (hashes[2], hashes[0]), args.loyaltools)
        for mode, name in ((1, "matched-instances"), (2, "ambiguous-instances"), (3, "missing-donor")):
            _, runtime, _, client = start(fixture, mcp_case, McpClient, args.native_shader, name, mod, vs,
                                          instanced=True, merged=mode, palette_pool_size=1)
            try:
                for _ in range(10):
                    capture = client.call("apmi_capture_frame", contents="buffers")
                    replaced = draw_numbers(client, origin="xxmi", call="DrawIndexedInstanced", shader=vs)
                    native = draw_numbers(client, origin="game", call="DrawIndexedInstanced", shader=vs)
                    computes = draw_numbers(client, origin="xxmi", call="Dispatch")
                    if (mode == 1 and len(replaced) == 2) or (mode != 1 and len(computes) >= 4):
                        break
                report["scenarios"].append(dict(name=name, game=native, replacement=replaced, compute=computes,
                                                palette_pool_size=1, capture=capture))
                log = (runtime / "d3d11_log.txt").read_text(errors="replace")
                assert not re.search(r"WARNING|ERROR|Failed to|Unrecognized", log, re.I), log[-3000:]
                if mode != 1:
                    assert len(computes) >= 4 and len(native) == 2 and not replaced, report["scenarios"][-1]
                    assert all(len(raw(client, draw, "vb0")) == 120 for draw in native)
                    continue

                assert len(replaced) == 2 and not native, report["scenarios"][-1]
                max_error = 0.0
                for number, draw in enumerate(replaced):
                    info = client.call("apmi_get_draw", draw=draw)
                    assert info["args"]["instance_count"] == 2 and info["args"]["first_instance"] == 1
                    current = list(struct.iter_unpack("<10f", raw(client, draw, "vb0")))
                    previous = list(struct.iter_unpack("<10f", raw(client, draw, "vb3")))
                    instance_x = number * 2
                    offset = current[0][0] - rest[0][0] - instance_x
                    bone_y = (0.25 + number * 0.5) * 0.5
                    assert abs(abs(offset) - 0.25) < 1e-6, (number, current[0])
                    for poses, translation in ((current, instance_x + offset), (previous, instance_x - offset)):
                        assert len(poses) == len(rest)
                        error = max(abs(a - b) for v, p in zip(poses, rest)
                                    for a, b in zip(v, (p[0] + translation, p[1] + bone_y, *p[2:])))
                        max_error = max(max_error, error)
                assert max_error < 1e-6, max_error
                report["scenarios"][-1]["max_error"] = max_error
            finally:
                client.close()
        report["passed"] = True
    finally:
        fixture.cleanup()
        evidence = fixture.RUN / "merged-skeleton-evidence.json"
        evidence.write_text(json.dumps(report, indent=2), encoding="utf-8")
        print("Evidence:", evidence, flush=True)


if __name__ == "__main__":
    main()
