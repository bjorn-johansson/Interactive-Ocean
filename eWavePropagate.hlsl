// Unnamed technique, shader eWavePropagate
/*$(ShaderResources)*/
#include "eWave.hlsli"

/*$(_compute:CSPropagate)*/(uint3 DTid : SV_DispatchThreadID)
{
	if (all(DTid.xy == uint2(0, 0)))
	{
		_FourierDisplacementTexture[DTid.xy] = float4(0.f,0.f,0.f,0.f);
		return;
	}
        
	//hTilde1 & phiTilde1 in Tessendorfs equations.
	float4 hv = _FourierDisplacementTexture[DTid.xy];

	float g = /*$(Variable:_Gravity)*/;
	float dt = /*$(Variable:iTimeDelta)*/;
	//dt = min(dt, 0.0333f); //could explode if frametime is huge, but probably wont.

	int2 n = int2(DTid.xy);
	if (n.x >= int(SIZE / 2)) n.x -= int(SIZE);
	if (n.y >= int(SIZE / 2)) n.y -= int(SIZE);

	float fWaveDelta = TWO_PONY_PI / /*$(Variable:_EWaveSimSize)*/; // Frequency step size
	float2 k = float2(n) * fWaveDelta;             // Wave vector in frequency domain
	float kMag = length(k);                        // Wave magnitude
	float dispersion = DeepwaterDispersion(kMag, g);


	float dispDt = dispersion * dt;

	//eq 64 & 65 in paper
	float2 h2 = cos(dispDt) * hv.xy + (kMag / dispersion) * sin(dispDt) * hv.zw;
	float2 v2 = cos(dispDt) * hv.zw - (g / dispersion) * sin(dispDt) * hv.xy;

	//possibly horizontal disp? check eq 47 in paper. TODO
	//// Multiplying complex h2 (re, im) by -i yields (im, -re)
	//float choppiness = 3.3f;
	//float2 kNorm = k / kMag;
	//float2 minusI_h2 = float2(h2.y, -h2.x);

	//float2 dxTilde = choppiness * kNorm.x * minusI_h2;
	//float2 dzTilde = choppiness * kNorm.y * minusI_h2;
	_FourierDisplacementTexture[DTid.xy] = float4(h2,v2);
}

/*
Shader Resources:
	Texture _FourierDisplacementTexture (as UAV)
*/
