#include "MergedSkeleton.hlsli"

ByteAddressBuffer SkeletonPoses : register(t1);
RWStructuredBuffer<Bone> MergedSkeleton : register(u0);
RWStructuredBuffer<Bone> PreviousMergedSkeleton : register(u1);
RWBuffer<float> SkeletonStatus : register(u2);

groupshared uint poses[2][MAX_COMPONENTS];
groupshared bool ready;

uint MatchConfig(uint components, uint first, uint second)
{
    return 16 + 32 * components + 36 * (first * components + second);
}

bool SameBone(uint first, uint second)
{
    [unroll] for (uint column = 0; column < 64; column += 16) {
        if (any(SkeletonPoses.Load4(first + column) != SkeletonPoses.Load4(second + column))) return false;
    }
    return true;
}

bool MatchPose(uint edge, uint firstPose, uint secondPose)
{
    uint anchors = SkeletonConfig.Load(edge);
    for (uint index = 0; index < anchors; ++index) {
        uint2 bone = SkeletonConfig.Load2(edge + 4 + index * 8);
        if (!SameBone(firstPose + 16 + bone.x * 64, secondPose + 16 + bone.y * 64)) return false;
    }
    return true;
}

bool MatchInstance(uint4 layout, uint other, uint edge, uint frame, uint pose, uint otherPose)
{
    if (!MatchPose(edge, pose, otherPose)) return false;
    uint4 component = SkeletonConfig.Load4(ComponentConfig(other));
    if (SkeletonPoses.Load(PoseAddress(layout, component, frame, 0) + 8) != 0) return false;
    [loop] for (uint slot = 0; slot < layout.w; ++slot) {
        uint address = PoseAddress(layout, component, frame, slot);
        if (address != otherPose && SkeletonPoses.Load(address) == frame &&
            MatchPose(edge, pose, address)) return false;
    }
    return true;
}

uint FindPose(uint which, uint4 layout, uint target, uint frame)
{
    uint4 component = SkeletonConfig.Load4(ComponentConfig(target));
    if (SkeletonPoses.Load(PoseAddress(layout, component, frame, 0) + 8) != 0) return NO_POSE;

    uint result = NO_POSE;
    [loop] for (uint slot = 0; slot < layout.w; ++slot) {
        uint address = PoseAddress(layout, component, frame, slot);
        if (SkeletonPoses.Load(address) != frame) continue;

        bool linked = false;
        bool match = true;
        [loop] for (uint other = 0; other < layout.x; ++other) {
            if (poses[which][other] == NO_POSE) continue;
            uint edge = MatchConfig(layout.x, target, other);
            if (SkeletonConfig.Load(edge) == 0) continue;
            linked = true;
            if (!MatchInstance(layout, other, edge, frame, address, poses[which][other])) {
                match = false;
                break;
            }
        }
        if (linked && match) {
            if (result != NO_POSE) return NO_POSE;
            result = address;
        }
    }
    return result;
}

bool ResolvePose(uint which, uint4 layout, uint target, uint latest, uint resource)
{
    if (!latest || !resource || target >= layout.x || layout.x > MAX_COMPONENTS) return false;
    [loop] for (uint index = 0; index < layout.x; ++index) poses[which][index] = NO_POSE;

    uint config = ComponentConfig(target);
    uint4 component = SkeletonConfig.Load4(config);
    uint missing = SkeletonConfig.Load(config + 16);
    uint frame = latest;
    uint frameCount = which == 0 ? POSE_FRAMES - 1 : POSE_FRAMES;
    [loop] for (uint age = 0; age < frameCount && age < latest; ++age) {
        uint stamp = latest - age;
        [loop] for (uint slot = 0; slot < layout.w; ++slot) {
            uint address = PoseAddress(layout, component, stamp, slot);
            if (all(SkeletonPoses.Load2(address) == uint2(stamp, resource))) {
                poses[which][target] = address;
                frame = stamp;
                break;
            }
        }
        if (poses[which][target] != NO_POSE) break;
    }
    if (poses[which][target] == NO_POSE) return false;
    missing &= ~(1u << target);

    // An intermediary may share pose anchors with both components.
    [loop] for (uint step = 0; step < layout.x && missing; ++step) {
        bool progress = false;
        [loop] for (uint other = 0; other < layout.x; ++other) {
            if (poses[which][other] != NO_POSE) continue;
            uint address = FindPose(which, layout, other, frame);
            if (address == NO_POSE) continue;
            poses[which][other] = address;
            missing &= ~(1u << other);
            progress = true;
        }
        if (!progress) break;
    }
    return missing == 0;
}

Bone ReadBone(uint address, uint index)
{
    uint first = address + 16 + index * 64;
    Bone bone;
    bone.c0 = SkeletonPoses.Load4(first);
    bone.c1 = SkeletonPoses.Load4(first + 16);
    bone.c2 = SkeletonPoses.Load4(first + 32);
    bone.c3 = SkeletonPoses.Load4(first + 48);
    return bone;
}

[numthreads(64, 1, 1)]
void main(uint lane : SV_GroupIndex)
{
    uint4 layout = SkeletonConfig.Load4(0);
    float4 input = IniParams[80];
    bool previous = input.w != 0;
    uint target = (uint)input.x;
    if (lane == 0) {
        ready = ResolvePose(0, layout, target, (uint)input.z, asuint(input.y));
        if (ready && previous) {
            ready = ResolvePose(1, layout, target, (uint)input.z, asuint(IniParams[81].x));
        }
        SkeletonStatus[0] = ready ? 1 : 0;
    }
    GroupMemoryBarrierWithGroupSync();
    if (!ready) return;

    uint required = SkeletonConfig.Load(ComponentConfig(target) + 16);
    [loop] for (uint index = 0; index < layout.x; ++index) {
        if ((required & (1u << index)) == 0) continue;
        uint2 range = SkeletonConfig.Load2(ComponentConfig(index));
        for (uint local = lane; local < range.y; local += 64) {
            MergedSkeleton[range.x + local] = ReadBone(poses[0][index], local);
            if (previous) PreviousMergedSkeleton[range.x + local] = ReadBone(poses[1][index], local);
        }
    }
}
