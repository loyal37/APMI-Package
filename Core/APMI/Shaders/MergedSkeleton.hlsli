// APMI palette layout. Match the config records written by LoyalTools.
#define MAX_COMPONENTS 32
#define POSE_FRAMES 3
#define NO_POSE 0xffffffffu

struct Bone {
    uint4 c0, c1, c2, c3;
};

ByteAddressBuffer SkeletonConfig : register(t0);
Texture1D<float4> IniParams : register(t120);

uint ComponentConfig(uint component)
{
    return 16 + 32 * component;
}

uint PoseAddress(uint4 layout, uint4 component, uint frame, uint slot)
{
    return (frame % POSE_FRAMES) * layout.z + component.z + slot * component.w;
}
