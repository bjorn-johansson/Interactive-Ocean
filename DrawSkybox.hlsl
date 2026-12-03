// Unnamed technique, shader CSSkybox
/*$(ShaderResources)*/
#include "s2h.hlsl"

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

    float2 px = float2(DTid.xy) + 0.5f;
    float2 screenPos = px / float2(dims) * 2.0f - 1.0f;
    screenPos.y = -screenPos.y;

    float3 cameraPos = /*$(Variable:CameraPos)*/;
    float3 fogColor  = /*$(Variable:_FogColor)*/;

    float4 worldNear = mul(float4(screenPos, 1.0f, 1.0f), /*$(Variable:InvViewProjMtx)*/);
    float3 rayDir    = normalize(worldNear.xyz / worldNear.w - cameraPos);

    float3 sky = SampleSkybox(/*$(Variable:Skybox)*/, rayDir);

    // Fade skybox into fogColor at the horizon (rayDir.y <= 0) so the ocean edge blends seamlessly
    float horizonFog = pow(1.0f - saturate(rayDir.y), max(float(/*$(Variable:_HorizonFogPower)*/), 0.1f));
    sky = lerp(sky, fogColor, horizonFog);

    // Compute directional sun vector matching PSOcean
    float sunAzimuthRad   = radians(float(/*$(Variable:_SunAzimuth)*/));
    float sunElevationRad = radians(float(/*$(Variable:_SunElevation)*/));
    float cosElev         = cos(sunElevationRad);
    float3 L_sun          = normalize(float3(
        cosElev * sin(sunAzimuthRad),
        sin(sunElevationRad),
        cosElev * cos(sunAzimuthRad)
    ));

    // Draw debug sun disc in 2D pixel space with s2h.hlsl
    ContextGather ui;
    s2h_init(ui, px);

    float4 sunClip = mul(float4(cameraPos + L_sun * 1000.0f, 1.0f), /*$(Variable:ViewProjMtx)*/);
    if (sunClip.w > 0.0f)
    {
        float2 sunNDC = sunClip.xy / sunClip.w;
        float2 sunPx  = (float2(sunNDC.x, -sunNDC.y) * 0.5f + 0.5f) * float2(dims);

        // Project a point offset by _SunAngularRadius to match the ocean specular disc size
        float sunAngularRadius = max(float(/*$(Variable:_SunAngularRadius)*/), 1e-4f);
        float3 upRef      = abs(L_sun.y) < 0.99f ? float3(0.0f, 1.0f, 0.0f) : float3(1.0f, 0.0f, 0.0f);
        float3 sunTangent = normalize(cross(upRef, L_sun));
        float3 L_sunEdge  = normalize(L_sun + sunTangent * tan(sunAngularRadius));

        float4 edgeClip   = mul(float4(cameraPos + L_sunEdge * 1000.0f, 1.0f), /*$(Variable:ViewProjMtx)*/);
        float2 edgeNDC    = edgeClip.xy / max(edgeClip.w, 1e-4f);
        float2 edgePx     = (float2(edgeNDC.x, -edgeNDC.y) * 0.5f + 0.5f) * float2(dims);
        float sunRadiusPx = max(length(edgePx - sunPx), 6.0f);

        s2h_drawDisc(ui, sunPx, sunRadiusPx, float4(1.0f, 0.95f, 0.8f, 1.0f));
    }

    sky = sky * (1.0f - ui.dstColor.a) + ui.dstColor.rgb;

    _RenderTarget[DTid.xy] = float4(sky, 1.0f);
}

/*
Shader Resources:
    Texture _RenderTarget (as UAV)
*/