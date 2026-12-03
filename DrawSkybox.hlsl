// Unnamed technique, shader CSSkybox
/*$(ShaderResources)*/

#include "s2h.hlsl"
#include "s2h_3d.hlsl"

float3 SampleSkybox(int skyboxIndex, float3 dir)
{
    switch (skyboxIndex)
    {
    default:
    case 0: return /*$(ImageCube:Skyboxes/Vasa/Vasa%s.png:RGBA8_UNorm:float4:true)*/.SampleLevel(LinearWrap, dir, 0).rgb;
    case 1: return /*$(ImageCube:Skyboxes/AshCanyon/AshCanyon%s.png:RGBA8_UNorm:float4:true)*/.SampleLevel(LinearWrap, dir, 0).rgb;
    case 2: return /*$(ImageCube:Skyboxes/Marriot/Marriot%s.png:RGBA8_UNorm:float4:true)*/.SampleLevel(LinearWrap, dir, 0).rgb;
    }
}

/*$(_compute:CSSkybox)*/ (uint3 DTid: SV_DispatchThreadID)
{
    uint2 dims;
    _RenderTarget.GetDimensions(dims.x, dims.y);
    if (DTid.x >= dims.x || DTid.y >= dims.y) return;

    float2 screenPos = (float2(DTid.xy) + 0.5f) / float2(dims) * 2.0f - 1.0f;
    screenPos.y = -screenPos.y;

    float3 cameraPos = /*$(Variable:CameraPos)*/;
    float3 fogColor = /*$(Variable:_FogColor)*/;
    float depth = _Depth[DTid.xy];

    // 1. Geometry pixels (ocean): reconstruct world position from Reverse-Z depth and apply Z-fog
    if (depth != 0.0f)
    {
        float4 worldPosH = mul(float4(screenPos, depth, 1.0f), /*$(Variable:InvViewProjMtx)*/);
        float3 worldPos = worldPosH.xyz / worldPosH.w;

        float dist = length(worldPos - cameraPos);
        float fogDist = max(0.0f, dist - float(/*$(Variable:_FogStart)*/));
        float fogDensity = float(/*$(Variable:_FogDensity)*/);
        float fogFactor = 1.0f - exp(-pow(fogDist * fogDensity, 2.0f));

        float4 sceneColor = _RenderTarget[DTid.xy];
        _RenderTarget[DTid.xy] = float4(lerp(sceneColor.rgb, fogColor, saturate(fogFactor)), sceneColor.a);
        return;
    }

    // 2. Sky pixels (depth == 0.0f in Reverse-Z): draw skybox, sun, and horizon fog
    float4 worldNear = mul(float4(screenPos, 1.0f, 1.0f), /*$(Variable:InvViewProjMtx)*/);
    float3 rayDir = normalize(worldNear.xyz / worldNear.w - cameraPos);

    float3 sky = SampleSkybox(/*$(Variable:Skybox)*/, rayDir);

    Context3D ctx;
    s2h_init(ctx, cameraPos, rayDir);
    s2h_drawSphereWS(ctx, /*$(Variable:_SunPosition)*/, float4(1.0f, 0.85f, 0.2f, 1.0f), 2.0f);
    sky = sky * (1.0f - ctx.dstColor.a) + ctx.dstColor.rgb;

    // Fade skybox into fogColor at the horizon (rayDir.y <= 0) so the ocean edge blends seamlessly
    float horizonFog = pow(1.0f - saturate(rayDir.y), max(float(/*$(Variable:_HorizonFogPower)*/), 0.1f));
    sky = lerp(sky, fogColor, horizonFog);

    _RenderTarget[DTid.xy] = float4(sky, 1.0f);
}

/*
Shader Resources:
    Texture _Depth (as SRV)
    Texture _RenderTarget (as UAV)
*/