// Unnamed technique, shader CSSkybox
/*$(ShaderResources)*/
#include "GoodIBL/IBL.hlsli"


/*$(_compute:CSSkybox)*/ (uint3 DTid: SV_DispatchThreadID)
{
    float2 uv = (float2(DTid.xy) + 0.5f) / float2(/*$(Variable:RenderTargetResolution)*/.xy);
    float2 ndc = float2(uv.x * 2.0f - 1.0f, 1.0f - uv.y * 2.0f);

    const float4x4 invViewProj = transpose(/*$(Variable:InvViewProjMtx)*/);
    float4 worldFar = mul(invViewProj, float4(ndc, 1.0f, 1.0f));
    float3 dir = normalize(worldFar.xyz / worldFar.w - /*$(Variable:CameraPos)*/);

    float2 uvEq = equirectUV(dir, /*$(Variable:EnvRotationY)*/);
    float3 env = EnvTexture.SampleLevel(EnvSampler, uvEq, 0).rgb * /*$(Variable:EnvIntensity)*/; //blur/lod background by changing mip
    _RenderTarget[DTid.xy] = float4(env, 1.0f);
}

/*
Shader Resources:
    Texture _RenderTarget (as UAV)
*/