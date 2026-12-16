// Unnamed technique, shader VSOcean
/*$(ShaderResources)*/

struct VSInput
{
    uint vertexID   : SV_VertexID;
    uint instanceId : SV_InstanceID;
};

struct VSOutput // AKA PSInput
{
    float4 position     : SV_POSITION;
    float3 worldPos     : TEXCOORD0;
    float2 baseXZ       : TEXCOORD1;
    float3 displacement : TEXCOORD2;
};

VSOutput VSmain(VSInput input)
{
    VSOutput ret = (VSOutput)0;
    
    const uint quadCount = 512u;
    const uint vertCountSide = quadCount + 1u;
    float simWSSize = float(/*$(Variable:_WorldPatchSizeSide)*/);

    uint2 gridCoord = uint2(input.vertexID % vertCountSide, input.vertexID / vertCountSide);
    // Normalized [0, 1] -> [-1, 1] grid coordinates
    float2 gridUV = float2(gridCoord) / float(quadCount);
    float2 ndc = gridUV * 2.0f - 1.0f;

    // Linear + cubic blend prevents sub-millimeter triangles at ndc = 0 while stretching to the horizon
    float2 ndc2 = ndc * ndc;
    float2 warped = lerp(ndc, ndc * ndc2, 0.8f);

    // Anchor patch center to CameraPos (snapped to 10m grid so vertices don't swim as camera moves)
    float3 cameraPos = /*$(Variable:CameraPos)*/;
    float2 patchCenter = floor(cameraPos.xz / 10.0f) * 10.0f;

    float3 basePos = float3(
        patchCenter.x + warped.x * (0.5f * simWSSize),
        0.0f,
        patchCenter.y + warped.y * (0.5f * simWSSize)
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

    if(/*$(Variable:_eWave)*/)
    {
        float eWaveSimSize = /*$(Variable:_EWaveSimSize)*/;
        float2 uv = (basePos.xz - /*$(Variable:_EWavePosition)*/) / eWaveSimSize + 0.5f;
        float3 disp = _eWaveDisplacementTexture.SampleLevel(LinearClamp, uv, 0).zxw; //read as yDisplacement, velocitypotential, xDisplacement, zDisplacement. should probably be x,y,z,vp instead
        disp.xz *= /*$(Variable:HorizontalStrength)*/;
        totalDisplacement += disp;
    }
    float3 worldPos = basePos + totalDisplacement;
    //worldPos.y -= 1.f;

    ret.position     = mul(float4(worldPos, 1.0f), /*$(Variable:ViewProjMtx)*/);
    ret.worldPos     = worldPos;
    ret.baseXZ       = basePos.xz;
    ret.displacement = totalDisplacement;
    return ret;
}

/*
Shader Resources:
    Texture _OceanDisplacementTextures (as SRV)
    Texture _eWaveDisplacementTexture (as SRV)
*/