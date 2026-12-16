// InteractiveOcean technique, shader CSeWaveTrim
/*$(ShaderResources)*/
#include "eWave.hlsli"

float3 getAmbientOceanDisp(Texture3D<float4> oceanDispTex, sampler Sampler, float2 worldXZ)
{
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

    float3 dispA = 0.0f;

    [unroll]
    for (int i = 0; i < 4; ++i)
    {
        if (!useLayer[i])
            continue;

        float2 uv = worldXZ / layerSimulationSizes[i];
        float w   = (float(i) + 0.5f) / 4.0f;
        dispA += oceanDispTex.SampleLevel(Sampler, float3(uv, w), 0).xyz;
    }
    return dispA;
}


/*$(_compute:main)*/(uint3 DTid : SV_DispatchThreadID)
{
    if(all(DTid.xy == 0))
        _PrevPos[0] = /*$(Variable:_EWavePosition)*/;
    uint2 res = /*$(Variable:_EWaveResolution)*/;
	float2 simUV   = (float2(DTid.xy) + 0.5f) / float2(res);
	
    const float O = saturate(_OcclusionMap.SampleLevel(LinearClamp, simUV, 0).x);
    float2 hv        = _DisturbanceTexture[DTid.xy].xy; //height / velocity potential
    float2 horizDisp = _HorizontalDistTexture[DTid.xy].xy; //Dx / Dz
    float height   = hv.x;
    float velocity = hv.y;

    //eq 74, Suppress existing eWave height inside occluded areas
    height    *= O;
	velocity  *= O;
    horizDisp *= O;

//commented out rn so i dont ahve to read the ocean textures again
    //// Cancel out ambient ocean 3D displacement inside occluded areas. 
    ////This when summed together with the ocean will cancel out to a flat plane. (mostly, finite diff error will remain)
    //float3 dispA = getAmbientOceanDisp(_OceanDisplacementTextures, LinearWrap, worldXZ);
    //float invHorizStrength = 1.0f / max(float(/*$(Variable:HorizontalStrength)*/), 1e-4f);
    //height    -= dispA.y * (1.0f - O);
    //horizDisp -= dispA.xz * invHorizStrength * (1.0f - O);

    //trim / boundary conditions
    float trim = getBoundaryScalar(simUV, 0.05f, 0.05f);
    
    height    *= trim;
    velocity  *= trim;
    horizDisp *= trim;

	_EWaveStateTexture[DTid.xy] = float4(height, velocity, horizDisp);
}

/*
Shader Resources:
	Texture _DisturbanceTexture (as SRV)
	Texture _HorizontalDistTexture (as SRV)
	Texture _OcclusionMap (as SRV)
    Texture _EWaveStateTexture (as UAV)
    Buffer _PrevPos (as UAV)
*/
