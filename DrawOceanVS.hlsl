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
    float2 baseXZ   : TEXCOORD1;
    float3 displacement : TEXCOORD2;
};

VSOutput VSmain(VSInput input)
{
    VSOutput ret = (VSOutput)0;

    const uint quadCount = 2047u;
    float simWSSize = /*$(Variable:_WorldPatchSizeSide)*/;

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
        (gridUV.x - 0.5f) * simWSSize,
        0.0f,
        (gridUV.y - 0.5f) * simWSSize
    );

    float layerSimulationSizes[4] = {
        float(/*$(Variable:SimulationSizeInMeters1)*/),
        float(/*$(Variable:SimulationSizeInMeters2)*/),
        float(/*$(Variable:SimulationSizeInMeters3)*/),
        float(/*$(Variable:SimulationSizeInMeters4)*/)
    };

    bool useLayer[4] = {
        /*$(Variable:_UseLayer1)*/,
        /*$(Variable:_UseLayer2)*/,
        /*$(Variable:_UseLayer3)*/,
        /*$(Variable:_UseLayer4)*/
    };
    
    float3 totalDisplacement = float3(0.0f, 0.0f, 0.0f);
    [unroll]
    for (int i = 0; i < 4; ++i)
    {
        if (!useLayer[i])
            continue;
        float2 uv = basePos.xz / layerSimulationSizes[i];
        float w = (float(i) + 0.5f) / 4.0f;
        totalDisplacement += _OceanDisplacementTextures.SampleLevel(LinearWrap, float3(uv, w), 0).xyz;
    }

    float3 worldPos = basePos + totalDisplacement;

    ret.position = mul(float4(worldPos, 1.0f), /*$(Variable:ViewProjMtx)*/);
    ret.worldPos = worldPos;
    ret.baseXZ = basePos.xz;
    ret.displacement = totalDisplacement;
    return ret;
}
/*
Shader Resources:
    Texture _OceanDisplacementTextures (as SRV)
*/