#include "MergedSkeleton.hlsli"

StructuredBuffer<Bone> NativeBones : register(t2);
RWByteAddressBuffer SkeletonPoses : register(u0);

groupshared uint poseAddress;

[numthreads(64, 1, 1)]
void main(uint lane : SV_GroupIndex)
{
    float4 input = IniParams[80];
    uint4 layout = SkeletonConfig.Load4(0);
    uint config = ComponentConfig((uint)input.x);
    uint4 component = SkeletonConfig.Load4(config);
    uint frame = (uint)input.z;
    uint resource = asuint(input.y);
    uint count, stride;
    NativeBones.GetDimensions(count, stride);
    if (count != component.y || stride != 64 ||
        any((uint2)IniParams[81].xy != SkeletonConfig.Load2(config + 20))) return;

    if (lane == 0) {
        uint freeAddress = NO_POSE;
        poseAddress = NO_POSE;
        [loop] for (uint slot = 0; slot < layout.w; ++slot) {
            uint address = PoseAddress(layout, component, frame, slot);
            uint2 pose = SkeletonPoses.Load2(address);
            if (pose.x == frame && pose.y == resource) {
                poseAddress = address;
                break;
            }
            if (pose.x != frame && freeAddress == NO_POSE) freeAddress = address;
        }

        if (poseAddress == NO_POSE) {
            poseAddress = freeAddress;
            if (poseAddress == NO_POSE) {
                // A truncated candidate set cannot be used to resolve an instance.
                SkeletonPoses.Store(PoseAddress(layout, component, frame, 0) + 8, 1);
            } else {
                SkeletonPoses.Store4(poseAddress, uint4(frame, resource, 0, 0));
            }
        }
    }
    GroupMemoryBarrierWithGroupSync();
    if (poseAddress == NO_POSE) return;

    for (uint index = lane; index < count; index += 64) {
        Bone bone = NativeBones[index];
        uint address = poseAddress + 16 + index * 64;
        SkeletonPoses.Store4(address, bone.c0);
        SkeletonPoses.Store4(address + 16, bone.c1);
        SkeletonPoses.Store4(address + 32, bone.c2);
        SkeletonPoses.Store4(address + 48, bone.c3);
    }
}
