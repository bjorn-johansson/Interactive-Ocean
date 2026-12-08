// Unnamed technique, shader CSComputeDisturbance
/*$(ShaderResources)*/

//based on Tessendorfs eWave implementation described in https://jtessen.people.clemson.edu/reports/papers_files/simdoc.pdf

#include "eWave.hlsli"




/*

TODO:
fix dt usage
consider if horizontal disp is worth it.
consider if normals should be FFTd, they seem pretty meh.
might be an artifact of the texture resolution rather than forward diff though

*/



float getAmbientOceanSim(sampler Sampler, float2 worldXZ)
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

    float hA = 0.f;

    [unroll]
    for (int i = 0; i < 4; ++i)
    {
        if (!useLayer[i])
            continue;

        float2 uv = worldXZ / layerSimulationSizes[i];
        float w   = (float(i) + 0.5f) / 4.0f;
        hA += _OceanDisplacementTextures.SampleLevel(Sampler, float3(uv, w), 0).y;
    }
    return hA;
}



/*$(_compute:CSAddDisturbance)*/(uint3 DTid : SV_DispatchThreadID)
{

	float eWaveSimSize = float(/*$(Variable:_EWaveSimSize)*/);
    float dt = float(/*$(Variable:iTimeDelta)*/);
	//dt = min(dt, 0.0333f); //could explode if frametime is huge, but probably wont.


    // Map texel center [0, 1] to world XZ centered at origin
    uint2 res = /*$(Variable:_EWaveResolution)*/;
	float2 simUV = (float2(DTid.xy) + 0.5f) / float2(res);
    // Reproject into previous frame's window UV
    float2 prevUV = simUV + (/*$(Variable:_EWavePosition)*/ - _PrevPos[0]) / eWaveSimSize;
    bool inBounds = all(prevUV >= 0.0f) && all(prevUV <= 1.0f);


    const float O = saturate(_OcclusionMap.SampleLevel(LinearClamp, simUV, 0).x);
    float2 hv = inBounds ? _EWaveStateTexture.SampleLevel(LinearClamp, prevUV, 0).xy : 0.0f;
    if(/*$(Variable:ResetEwave)*/)
        hv *= 0;

    float height   = hv.x;
    float velocity = hv.y;

    //eq 74, Suppress existing eWave stuff inside occluded areas
    height *= O;
    velocity *= O;

    //eq 75, sources, could potentially use a separate map from occluders.
    float Sh = (1.0f - O) * float(/*$(Variable:_OcclusionMapSourceScalar)*/);

    //TODO: add in impulses and general drift here
    float Sv = 0.f;

    //dampening scheme (eq 72 & 73)
    if(/*$(Variable:_ApplyRelaxationTime)*/)
    {
        float tau = /*$(Variable:_EWaveRelaxationTime)*/;
        tau = max(tau, 0.0001f);
        float tauExp = exp(-dt/tau);
        height = height * tauExp + tau * Sh * (1 - tauExp);
        velocity = velocity * tauExp + tau * Sv * (1 - tauExp);
    }
    else
    {
        height += Sh * dt;
        velocity += Sv * dt;
    }
       
    
    //eq 77 have ambient waves propagate back out of obstruction
    float2 worldXZ = (simUV - 0.5f) * eWaveSimSize;
    worldXZ +=  /*$(Variable:_EWavePosition)*/;
    float hA = getAmbientOceanSim(LinearWrap, worldXZ);
    height -= hA * (1 - O);

    float trim = getBoundaryScalar(simUV, 0.05f, 0.05f);    
    height *= trim;
    velocity *= trim;

    _DisturbanceTexture[DTid.xy] = float2(height, velocity);
}

/*
Shader Resources:
	Texture _DisturbanceTexture (as UAV)
    Texture _EWaveStateTexture (as SRV)
	Texture _OcclusionMap (as SRV)
	Texture _OceanDisplacementTextures (as SRV)
    Buffer _PrevPos (as SRV)
*/
