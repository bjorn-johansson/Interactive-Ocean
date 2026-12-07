// InteractiveOcean technique, shader PostProcessing
/*$(ShaderResources)*/

#include "GoodIBL/IBL.hlsli"

// ACES Filmic Tone Mapping (prevents harsh clipping on HDR GGX sun highlights)
float3 ACESFilm(float3 x)
{
    return saturate((x * (2.51f * x + 0.03f)) / (x * (2.43f * x + 0.59f) + 0.14f));
}
float3 aces_tonemap(float3 x)
{
    x = max(x, 0.0f);
    const float a = 2.51, b = 0.03, c = 2.43, d = 0.59, e = 0.14;
    float3 mapped = saturate((x * (a * x + b)) / (x * (c * x + d) + e));
    return pow(mapped, 1.0 / 2.2); // gamma correction
}

/*$(_compute:main)*/(uint3 DTid : SV_DispatchThreadID)
{
	uint2 res = /*$(Variable:RenderTargetResolution)*/.xy;

	float3 output = RenderTarget[DTid.xy].rgb;

	float2 uv    = (float2(DTid.xy) + 0.5f) / float2(res);
    float2 ndc   = float2(uv.x * 2.0f - 1.0f, 1.0f - uv.y * 2.0f);
    float  depth = DepthTarget[DTid.xy].r;

    float3 cameraPos = /*$(Variable:CameraPos)*/;
    float4 midH      = mul(float4(ndc, 0.5f, 1.0f), /*$(Variable:InvViewProjMtx)*/);
    float3 rayDir    = normalize(midH.xyz / midH.w - cameraPos);

    float  fogFactor = 0.0f;
    float3 fogColor  = sampleEnvLevel(SpecularIBL, LinearWrap, normalize(float3(rayDir.x, 0.05f, rayDir.z)), /*$(Variable:EnvRotationY)*/, /*$(Variable:EnvIntensity)*/, 5.0f);

    if (depth > 0.f)
    {
        float4 worldPosH = mul(float4(ndc, depth, 1.0f), /*$(Variable:InvViewProjMtx)*/);
        float3 worldPos  = worldPosH.xyz / worldPosH.w;
        float  dist      = length(worldPos - cameraPos);

        float fogDist    = max(0.0f, dist - float(/*$(Variable:_FogStart)*/));
        float fogDensity = float(/*$(Variable:_FogDensity)*/) / 100;
        fogFactor = saturate(1.0f - exp(-pow(fogDist * fogDensity, 2.0f)));
    }
    else
    {
        fogFactor = exp(-max(rayDir.y, 0.0f) * float(/*$(Variable:_HorizonFogPower)*/));
    }
	output = lerp(output, fogColor, fogFactor);

	//output *= 0.5f * /*$(Variable:Exposure)*/; // magic divide by 2 to lower the default brightness.
	output *= exp2(float(/*$(Variable:ExposureEV)*/));
	output = aces_tonemap(output);
	
	DisplayTarget[DTid.xy] = float4(output, 1.0f);
}

/*
Shader Resources:
	Texture DisplayTarget (as UAV)
	Texture RenderTarget (as UAV)
	Texture DepthTarget (as SRV)
	Texture SpecularIBL (as SRV)
*/