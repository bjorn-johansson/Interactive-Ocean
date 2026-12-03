// Unnamed technique, shader CSSkybox
/*$(ShaderResources)*/

#include "s2h.hlsl"
#include "s2h_3d.hlsl"

/*$(_compute:CSSkybox)*/ (uint3 DTid: SV_DispatchThreadID)
{
uint2 dims;
    _RenderTarget.GetDimensions(dims.x, dims.y);
    if (DTid.x >= dims.x || DTid.y >= dims.y) return;

    // Skip pixels where the ocean was drawn (0.0f = Reverse-Z clear value)
    if (_Depth[DTid.xy] != 0.0f) return;

    float2 screenPos = (float2(DTid.xy) + 0.5f) / float2(dims) * 2.0f - 1.0f;
    screenPos.y = -screenPos.y;

    float4 world = mul(float4(screenPos, 1.0f, 1.0f), /*$(Variable:InvViewProjMtx)*/);
    float3 rayDir = normalize(world.xyz / world.w - /*$(Variable:CameraPos)*/);

    float3 sky = float3(0.0f, 0.0f, 0.0f);
    switch (/*$(Variable:Skybox)*/)
    {
    default:
    case 0: sky = /*$(ImageCube:Skyboxes/Vasa/Vasa%s.png:RGBA8_UNorm:float4:true)*/.SampleLevel(LinearWrap, rayDir, 0).rgb; break;
    case 1: sky = /*$(ImageCube:Skyboxes/AshCanyon/AshCanyon%s.png:RGBA8_UNorm:float4:true)*/.SampleLevel(LinearWrap, rayDir, 0).rgb; break;
    case 2: sky = /*$(ImageCube:Skyboxes/Marriot/Marriot%s.png:RGBA8_UNorm:float4:true)*/.SampleLevel(LinearWrap, rayDir, 0).rgb; break;
    }

    Context3D ctx;
    s2h_init(ctx, /*$(Variable:CameraPos)*/, rayDir);
    s2h_drawSphereWS(ctx, /*$(Variable:_SunPosition)*/, float4(1.0f, 0.85f, 0.2f, 1.0f), 2.f);

    sky = sky * (1.0f - ctx.dstColor.a) + ctx.dstColor.rgb;
    _RenderTarget[DTid.xy] = float4(sky, 1.0f);
}

/*
Shader Resources:
    Texture _Depth (as SRV)
    Texture _RenderTarget (as UAV)
*/