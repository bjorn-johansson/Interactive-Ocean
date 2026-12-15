// InteractiveOcean technique, shader CSeWaveTrim
/*$(ShaderResources)*/
#include "eWave.hlsli"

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
