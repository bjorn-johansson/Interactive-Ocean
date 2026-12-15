// Unnamed technique, shader eWavePropagate
/*$(ShaderResources)*/
#include "eWave.hlsli"

/*$(_compute:CSPropagate)*/(uint3 DTid : SV_DispatchThreadID)
{
if (all(DTid.xy == uint2(0, 0)) || DTid.x == (SIZE / 2) || DTid.y == (SIZE / 2))
{
    _FourierDisplacementTexture[DTid.xy]   = float4(0.f, 0.f, 0.f, 0.f);
    _FourierHorizontalDispTexture[DTid.xy] = float4(0.f, 0.f, 0.f, 0.f);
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

	// Horizontal displacement (eq 47): multiplying complex h2 (re, im) by -i yields (im, -re)
	// negate so vertices converge at crests
	float2 kNorm = k / kMag;
	float2 minusI_h2 = float2(h2.y, -h2.x);

	float2 dxTilde = -kNorm.x * minusI_h2;
	float2 dzTilde = -kNorm.y * minusI_h2;


	_FourierDisplacementTexture[DTid.xy]   = float4(h2, v2);
	_FourierHorizontalDispTexture[DTid.xy] = float4(dxTilde, dzTilde);
}

/*
Shader Resources:
	Texture _FourierDisplacementTexture (as UAV)
	Texture _FourierHorizontalDispTexture (as UAV)
*/
