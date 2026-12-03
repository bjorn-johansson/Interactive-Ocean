// Unnamed technique, shader VSOcean
/*$(ShaderResources)*/

struct VSInput
{
    uint vertexID   : SV_VertexID;
    uint instanceId : SV_InstanceID;
};

struct VSOutput // AKA PSInput
{
    float4 position : SV_POSITION;
    float3 worldPos : TEXCOORD0;
    float2 gridUV : TEXCOORD1;
};

VSOutput VSmain(VSInput input)
{
    VSOutput ret = (VSOutput)0;

    const uint quadCount = 2047u;
    const float simSize = 100.0f; // 100x100m patch in simulation space

    uint quadID = input.vertexID / 6u;
    uint corner = input.vertexID % 6u;

    // Clockwise quad triangles (front-facing from +Y)
    const uint2 offsets[6] = {
        uint2(0, 0), uint2(0, 1), uint2(1, 0),
        uint2(1, 0), uint2(0, 1), uint2(1, 1)
    };

    uint2 gridCoord = uint2(quadID % quadCount, quadID / quadCount) + offsets[corner];

    // Normalized [0, 1] UV across the 100x100m patch
    float2 gridUV = float2(gridCoord) / float(quadCount);

    // Centered [-50, 50] simulation-space base position
    float3 basePos = float3(
        (gridUV.x - 0.5f) * simSize,
        0.0f,
        (gridUV.y - 0.5f) * simSize
    );

    float tiles[4] = {
        float(/*$(Variable:Tiles1)*/),
        float(/*$(Variable:Tiles2)*/),
        float(/*$(Variable:Tiles3)*/),
        float(/*$(Variable:Tiles4)*/)
    };

    float3 totalDisplacement = float3(0.0f, 0.0f, 0.0f);
    [unroll]
    for (int i = 0; i < 4; ++i)
    {
        float2 uv = gridUV * tiles[i];
        totalDisplacement += _OceanDisplacementTextures.SampleLevel(LinearWrap, float3(uv, i), 0).xyz;
    }

    // Scale the 100x100m patch and its displacements uniformly into world space
    float3 worldPos = (basePos + totalDisplacement) * /*$(Variable:_OceanScale)*/;

    ret.position = mul(float4(worldPos, 1.0f), /*$(Variable:ViewProjMtx)*/);
    ret.worldPos = worldPos;
    ret.gridUV = gridUV;
    return ret;
}
/*
Shader Resources:
    Texture _OceanDisplacementTextures (as SRV)
*/