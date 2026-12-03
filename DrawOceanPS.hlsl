// Unnamed technique, shader PSOcean
/*$(ShaderResources)*/

struct PSInput // AKA VSOutput
{
    float4 position : SV_POSITION;
    float3 worldPos : TEXCOORD0;
    float2 gridUV : TEXCOORD1;
};

struct PSOutput
{
    float4 colorTarget : SV_Target0;
};

void SampleSkyIBL(int skyboxIndex, float3 N, float3 R, out float3 diffuseEnv, out float3 specEnv0, out float3 specEnv1)
{
    switch (skyboxIndex)
    {
    default:
    case 0: // Vasa
        diffuseEnv = /*$(ImageCube:Skyboxes/Vasa/VasaDiffuse%s.png:RGBA8_UNorm:float4:true)*/.SampleLevel(LinearWrap, N, 0).rgb;
        specEnv0 = /*$(ImageCube:Skyboxes/Vasa/Vasa0Specular%s.png:RGBA8_UNorm:float4:true)*/.SampleLevel(LinearWrap, R, 0).rgb;
        specEnv1 = /*$(ImageCube:Skyboxes/Vasa/Vasa1Specular%s.png:RGBA8_UNorm:float4:true)*/.SampleLevel(LinearWrap, R, 0).rgb;
        break;

    case 1: // AshCanyon
        diffuseEnv = /*$(ImageCube:Skyboxes/AshCanyon/AshCanyonDiffuse%s.png:RGBA8_UNorm:float4:true)*/.SampleLevel(LinearWrap, N, 0).rgb;
        specEnv0 = /*$(ImageCube:Skyboxes/AshCanyon/AshCanyon0Specular%s.png:RGBA8_UNorm:float4:true)*/.SampleLevel(LinearWrap, R, 0).rgb;
        specEnv1 = /*$(ImageCube:Skyboxes/AshCanyon/AshCanyon1Specular%s.png:RGBA8_UNorm:float4:true)*/.SampleLevel(LinearWrap, R, 0).rgb;
        break;

    case 2: // Marriot
        diffuseEnv = /*$(ImageCube:Skyboxes/Marriot/MarriotDiffuse%s.png:RGBA8_UNorm:float4:true)*/.SampleLevel(LinearWrap, N, 0).rgb;
        specEnv0 = /*$(ImageCube:Skyboxes/Marriot/Marriot0Specular%s.png:RGBA8_UNorm:float4:true)*/.SampleLevel(LinearWrap, R, 0).rgb;
        specEnv1 = /*$(ImageCube:Skyboxes/Marriot/Marriot1Specular%s.png:RGBA8_UNorm:float4:true)*/.SampleLevel(LinearWrap, R, 0).rgb;
        break;
    }
}

PSOutput PSOcean(PSInput input)
{
    PSOutput ret = (PSOutput)0;

    float tiles[4] = {
        float(/*$(Variable:Tiles1)*/),
        float(/*$(Variable:Tiles2)*/),
        float(/*$(Variable:Tiles3)*/),
        float(/*$(Variable:Tiles4)*/)
    };

    // 1. Accumulate gradients across all 4 cascades
    float2 totalSlope = float2(0.0f, 0.0f);
    [unroll]
    for (int i = 0; i < 4; ++i)
    {
        float2 uv = input.gridUV * tiles[i];
        totalSlope += _OceanSlopeTextures.Sample(LinearWrap, float3(uv, i)).xy;
    }

    // 2. Convert accumulated slope (dh/dx, dh/dz) to world-space normal
    float3 N = normalize(float3(-totalSlope.x, 1.0f, -totalSlope.y));

    // 3. Use N in your Blinn-Phong + IBL lighting
    float3 V = normalize(/*$(Variable:CameraPos)*/ -input.worldPos);
    float3 R = reflect(-V, N);
    float3 L = normalize(/*$(Variable:_SunPosition)*/ -input.worldPos);
    float3 H = normalize(L + V);

    // Sample diffuse irradiance and glossy specular cubemaps
    float3 diffuseEnv, specEnv0, specEnv1;
    SampleSkyIBL(/*$(Variable:Skybox)*/, N, R, diffuseEnv, specEnv0, specEnv1);

    // Blend 0Specular (mirror) and 1Specular (slightly rough) for a glossy water surface
    float roughness = 0.15f;
    float3 reflectionColor = lerp(specEnv0, specEnv1, roughness);

    // Schlick Fresnel: subtle reflection looking straight down (~4%), strong reflection toward the horizon
    float F0 = 0.04f; // Increase (e.g. 0.10 - 0.20) if you want stronger reflections at steep angles
    float NdotV = saturate(dot(N, V));
    float fresnel = F0 + (1.0f - F0) * pow(1.0f - NdotV, 5.0f);

    // Blinn-Phong water body + direct sun highlight
    float3 deepWaterColor = float3(0.02f, 0.09f, 0.16f);
    float3 diffuseColor = float3(0.05f, 0.25f, 0.40f);
    float3 specularColor = float3(1.00f, 0.98f, 0.92f);
    float shininess = 512.0f;

    float NdotL = saturate(dot(N, L));
    float NdotH = saturate(dot(N, H));

    float3 waterBody = deepWaterColor * diffuseEnv + diffuseColor * NdotL;
    float3 sunSpecular = specularColor * pow(NdotH, shininess);

    float3 color = lerp(waterBody, reflectionColor, fresnel) + sunSpecular + 0.05f;


    ret.colorTarget = float4(color, 1.0f);
    return ret;
}

/*
Shader Resources:
    Texture _OceanSlopeTextures (as SRV)
*/

