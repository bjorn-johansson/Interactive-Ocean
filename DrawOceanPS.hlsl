// Unnamed technique, shader PSOcean
// Ocean PBR Shader (Cook-Torrance GGX + Split-Sum Sky IBL + Height-Driven Crest SSS + Z-Fog)
/*$(ShaderResources)*/

#include "CookTorrance.hlsl"

struct PSInput // AKA VSOutput
{
    float4 position     : SV_POSITION;
    float3 worldPos     : TEXCOORD0;
    float2 baseXZ       : TEXCOORD1;
    float3 displacement : TEXCOORD2;
};

struct PSOutput
{
    float4 colorTarget : SV_Target0;
};

float3 ApplyEWaveNormal(float3 oceanNormal, float2 baseXZ)
{
    float eWaveSimSize = /*$(Variable:_EWaveSimSize)*/;
    const float texelStep = 1.0f / 512.0f;
    float dx = eWaveSimSize * texelStep;

    float2 uv = (baseXZ / eWaveSimSize) + 0.5f;
    float2 edgeFade = smoothstep(0.0f, 0.05f, uv) * (1.0f - smoothstep(0.95f, 1.0f, uv));
    float mask = edgeFade.x * edgeFade.y;

    // Early out outside the eWave patch
    if (mask <= 0.0f)
        return oceanNormal;

    // Forward differences (3 taps) for slopes dh/dx and dh/dz
    float hC = _eWaveDisplacementTexturePS.SampleLevel(LinearClamp, uv, 0).x;
    float hR = _eWaveDisplacementTexturePS.SampleLevel(LinearClamp, uv + float2(texelStep, 0.0f), 0).x;
    float hU = _eWaveDisplacementTexturePS.SampleLevel(LinearClamp, uv + float2(0.0f, texelStep), 0).x;

    float dhdx = ((hR - hC) / dx) * mask;
    float dhdz = ((hU - hC) / dx) * mask;

    // Combine slopes with existing ocean normal (N = normalize(-dh/dx, 1, -dh/dz))
    float2 oceanSlope = -oceanNormal.xz / max(oceanNormal.y, 1e-4f);
    float2 totalSlope = oceanSlope + float2(dhdx, dhdz);

    return normalize(float3(-totalSlope.x, 1.0f, -totalSlope.y));
}

// Exact Schlick Fresnel for dielectric water (avoids sclamp horizon attenuation in CookTorrance.hlsl)
float3 FresnelWater(float cosTheta, float3 F0)
{
    float b = saturate(1.0f - cosTheta);
    float b2 = b * b;
    return F0 + (1.0f - F0) * (b2 * b2 * b);
}

// Karis analytical Split-Sum BRDF approximation for environment reflections
float3 EnvBRDFApprox(float3 F0, float roughness, float NdotV)
{
    const float4 c0 = float4(-1.0f, -0.0275f, -0.572f, 0.022f);
    const float4 c1 = float4( 1.0f,  0.0425f,  1.040f, -0.040f);
    float4 r = roughness * c0 + c1;
    float a004 = min(r.x * r.x, exp2(-9.28f * NdotV)) * r.x + r.y;
    float2 AB = float2(-1.04f, 1.04f) * a004 + r.zw;
    return saturate(F0 * AB.x + AB.y);
}

// ACES Filmic Tone Mapping (prevents harsh clipping on HDR GGX sun highlights)
float3 ACESFilm(float3 x)
{
    return saturate((x * (2.51f * x + 0.03f)) / (x * (2.43f * x + 0.59f) + 0.14f));
}

void SampleSkyIBL(int skyboxIndex, float3 N, float3 R, out float3 diffuseEnv, out float3 specEnv0, out float3 specEnv1)
{
    switch (skyboxIndex)
    {
    default:
    case 0: // Vasa
        diffuseEnv = /*$(ImageCube:Skyboxes/Vasa/VasaDiffuse%s.png:RGBA8_UNorm:float4:true)*/.SampleLevel(LinearWrap, N, 0).rgb;
        specEnv0   = /*$(ImageCube:Skyboxes/Vasa/Vasa0Specular%s.png:RGBA8_UNorm:float4:true)*/.SampleLevel(LinearWrap, R, 0).rgb;
        specEnv1   = /*$(ImageCube:Skyboxes/Vasa/Vasa1Specular%s.png:RGBA8_UNorm:float4:true)*/.SampleLevel(LinearWrap, R, 0).rgb;
        break;

    case 1: // AshCanyon
        diffuseEnv = /*$(ImageCube:Skyboxes/AshCanyon/AshCanyonDiffuse%s.png:RGBA8_UNorm:float4:true)*/.SampleLevel(LinearWrap, N, 0).rgb;
        specEnv0   = /*$(ImageCube:Skyboxes/AshCanyon/AshCanyon0Specular%s.png:RGBA8_UNorm:float4:true)*/.SampleLevel(LinearWrap, R, 0).rgb;
        specEnv1   = /*$(ImageCube:Skyboxes/AshCanyon/AshCanyon1Specular%s.png:RGBA8_UNorm:float4:true)*/.SampleLevel(LinearWrap, R, 0).rgb;
        break;

    case 2: // Marriot
        diffuseEnv = /*$(ImageCube:Skyboxes/Marriot/MarriotDiffuse%s.png:RGBA8_UNorm:float4:true)*/.SampleLevel(LinearWrap, N, 0).rgb;
        specEnv0   = /*$(ImageCube:Skyboxes/Marriot/Marriot0Specular%s.png:RGBA8_UNorm:float4:true)*/.SampleLevel(LinearWrap, R, 0).rgb;
        specEnv1   = /*$(ImageCube:Skyboxes/Marriot/Marriot1Specular%s.png:RGBA8_UNorm:float4:true)*/.SampleLevel(LinearWrap, R, 0).rgb;
        break;
    }
}

// Procedural dual-layer wave interference caustics projected onto the refracted seabed
float ComputeProceduralCaustics(float2 xz)
{
    float2 p1 = xz * 1.35f;
    float2 p2 = float2(xz.x * 0.866f - xz.y * 0.5f, xz.x * 0.5f + xz.y * 0.866f) * 1.75f;

    float w1 = sin(p1.x + sin(p1.y * 1.3f)) + cos(p1.y + cos(p1.x * 1.1f));
    float w2 = sin(p2.x - cos(p2.y * 1.2f)) + cos(p2.y - sin(p2.x * 1.4f));

    float ridge1 = 1.0f - abs(w1 * 0.5f);
    float ridge2 = 1.0f - abs(w2 * 0.5f);
    return pow(saturate(ridge1 * ridge2), 3.0f) * 1.25f;
}

PSOutput PSOcean(PSInput input)
{
    PSOutput ret = (PSOutput)0;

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

    // 1. Compute distance and find finest active wave cascade as the reference scale
    float3 cameraPos = /*$(Variable:CameraPos)*/;
    float3 toCam = cameraPos - input.worldPos;
    float dist = length(toCam);
    float3 V = toCam / max(dist, 1e-4f);

    float minSimSize = 1e9f;
    [unroll]
    for (int j = 0; j < 4; ++j)
    {
        if (useLayer[j])
            minSimSize = min(minSimSize, layerSimulationSizes[j]);
    }
    minSimSize = max(minSimSize, 1e-3f);

    float filterStartDist = max(float(/*$(Variable:_MoireFilterStartDist)*/), 0.0f);
    float filterSoftness  = max(float(/*$(Variable:_MoireFilterSoftness)*/), 0.05f);

    // 2. Accumulate wave slopes with a C1-smooth start and C-infinity tail (zero hard cutoffs)
    float2 totalSlope = float2(0.0f, 0.0f);
    float filteredVariance = 0.0f;

    [unroll]
    for (int i = 0; i < 4; ++i)
    {
        if (!useLayer[i])
            continue;

        // Larger wave cascades automatically stay sharp proportionally further out
        float cascadeScale = layerSimulationSizes[i] / minSimSize;
        float cascadeStart = filterStartDist * cascadeScale;
        float transitionWidth = max(cascadeStart * filterSoftness, 1e-3f);

        // 1.0 up to cascadeStart, then rolls off smoothly without ever hitting a hard edge
        float x = max(0.0f, dist - cascadeStart) / transitionWidth;
        float cascadeWeight = 1.0f / (1.0f + x * x);

        float2 uv = input.baseXZ / layerSimulationSizes[i];
        float w = (float(i) + 0.5f) / 4.0f;
        totalSlope += _OceanSlopeTextures.Sample(LinearWrap, float3(uv, w)).xy * cascadeWeight;

        // Convert filtered wave slopes into microfacet roughness to preserve distant sheen
        filteredVariance += (1.0f - cascadeWeight) * 0.0025f;
    }

    // 3. Construct world-space normal and horizon-safe reflection vector
    float3 N = normalize(float3(-totalSlope.x, 1.0f, -totalSlope.y));
    N = ApplyEWaveNormal(N, input.baseXZ);

    float NdotV = saturate(dot(N, V));

    float3 R = reflect(-V, N);
    R.y = max(R.y, 0.05f);
    R = normalize(R);

    // 4. Smooth effective roughness (preserves distant gloss while suppressing sparkle noise)
    float baseRoughness = max(float(/*$(Variable:_WaterRoughness)*/), 0.04f);
    float effectiveRoughness = sqrt(saturate(baseRoughness * baseRoughness + 2.0f * filteredVariance));

    // 5. Direct Solar Disk Specular via CookTorrance.hlsl (directional sun from azimuth/elevation angles)
    float sunAzimuthRad   = radians(float(/*$(Variable:_SunAzimuth)*/));
    float sunElevationRad = radians(float(/*$(Variable:_SunElevation)*/));

    float cosElev = cos(sunElevationRad);
    float3 L_sun = normalize(float3(
        cosElev * sin(sunAzimuthRad),
        sin(sunElevationRad),
        cosElev * cos(sunAzimuthRad)
    ));

    float3 sunColor = float3(1.00f, 0.96f, 0.88f);
    float sunIntensity = float(/*$(Variable:_SunIntensity)*/);

    float sunAngularRadius = max(float(/*$(Variable:_SunAngularRadius)*/), 1e-4f);
    const float virtualSunDist = 10000.0f;
    float3 virtualSunPos = input.worldPos + L_sun * virtualSunDist;
    float sunRadius = virtualSunDist * sunAngularRadius;

    float3 areaLightPos;
    float sunRoughness = effectiveRoughness;
    float specScale;
    AreaLightSphere(virtualSunPos, cameraPos, input.worldPos, N,
                    sunRadius, areaLightPos, sunRoughness, specScale);

    float3 areaDl = areaLightPos - input.worldPos;
    LightingResult sunLight = ComputeLightingCheap(
        areaLightPos,
        cameraPos,
        sunColor,
        sunIntensity,
        dot(areaDl, areaDl),
        input.worldPos,
        N,
        float3(0.0f, 0.0f, 0.0f),
        0.0f,
        sunRoughness
    );

    float f0Scalar = float(/*$(Variable:_WaterF0)*/);
    float3 F0 = float3(f0Scalar, f0Scalar, f0Scalar);

    float3 L_area = snormalize(areaDl);
    float3 V_s = snormalize(cameraPos - input.worldPos);
    float3 H_area = snormalize(V_s + L_area);
    float HdotV = dot(H_area, V_s);

    float3 F_water = FresnelWater(HdotV, F0);
    float3 F_cook  = max(fresnelSchlick(HdotV, float3(0.04f, 0.04f, 0.04f)), float3(1e-5f, 1e-5f, 1e-5f));
    float3 directSpecular = sunLight.specular * specScale * (F_water / F_cook);

    // 6. Sky IBL Reflection
    float3 diffuseEnv, specEnv0, specEnv1;
    SampleSkyIBL(/*$(Variable:Skybox)*/, float3(0.0f, 1.0f, 0.0f), R, diffuseEnv, specEnv0, specEnv1);

    float3 envF = EnvBRDFApprox(F0, effectiveRoughness, NdotV);
    float3 sharpToGlossy = lerp(specEnv0, specEnv1, saturate(effectiveRoughness * 4.0f));
    float3 reflectionColor = lerp(sharpToGlossy, diffuseEnv, saturate((effectiveRoughness - 0.25f) / 0.75f));
    float3 skySpecular = reflectionColor * envF;

    // 7. Snell's-Law Refractive Depth, Beer-Lambert Absorption & Volume In-Scattering
    float waveHeight = input.displacement.y;
    float waterDepth = max(0.25f, float(/*$(Variable:_Depth)*/) + waveHeight);

    float3 N_refract = normalize(float3(-totalSlope.x * 0.25f, 1.0f, -totalSlope.y * 0.25f));
    float3 T = refract(-V, N_refract, 0.75f);
    if (dot(T, T) < 1e-5f)
        T = normalize(float3(-V.x * 0.75f, -1.0f, -V.z * 0.75f));

    float opticalPath = waterDepth / max(-T.y, 0.15f);
    float2 seabedXZ = input.worldPos.xz + T.xz * opticalPath;

    float3 extinctionCoeff = float3(0.42f, 0.14f, 0.07f);
    float3 transmittance = exp(-extinctionCoeff * opticalPath);

    float3 L_water = refract(-L_sun, float3(0.0f, 1.0f, 0.0f), 0.75f);
    float2 causticXZ = seabedXZ - L_water.xz * (waterDepth / max(-L_water.y, 0.2f));
    float causticDistRatio = dist / max(filterStartDist, 1.0f);
    float causticFilter = 1.0f / (1.0f + causticDistRatio * causticDistRatio);
    float caustics = ComputeProceduralCaustics(causticXZ) * causticFilter * exp(-opticalPath * 0.35f) * saturate(L_sun.y * 2.0f);

    //draw a square around the area simulated with eWave
    float eWaveHalfSize = 0.5f * float(/*$(Variable:_EWaveSimSize)*/);
    float2 dBox = abs(input.baseXZ) - eWaveHalfSize;
    float signedDistToEdge = length(max(dBox, 0.0f)) + min(max(dBox.x, dBox.y), 0.0f);

    // Anti-aliased line: at least 12cm wide up close, and at least ~2.5 pixels wide at distance
    float aa = max(fwidth(signedDistToEdge), 1e-4f);
    float lineHalfWidth = max(0.12f, aa * 1.25f);
    float edgeMask = 1.0f - smoothstep(lineHalfWidth - aa, lineHalfWidth + aa, abs(signedDistToEdge));

    float3 edgeAlbedo     = float3(1.0f, 0.25f, 0.10f);
    float3 seabedAlbedo   = lerp(float3(0.16f, 0.15f, 0.12f), edgeAlbedo, edgeMask);
    float3 seabedLight    = seabedAlbedo * (diffuseEnv + sunColor * sunIntensity * 0.12f * (1.0f + caustics));
    float3 refractedBottom = seabedLight * transmittance;

    float3 deepWaterColor = lerp(/*$(Variable:_DeepWaterColor)*/, edgeAlbedo, edgeMask);
    float sunVolumeGlow   = 0.08f * sunIntensity * (0.4f + 0.6f * saturate(L_sun.y));
    float3 volumeRadiance = deepWaterColor * (diffuseEnv * 2.5f + sunColor * sunVolumeGlow);
    float3 volumeInscatter = (1.0f - transmittance) * volumeRadiance;

    // 8. Height-Driven Wave-Crest Subsurface Scattering (SSS)
    float heightMin = float(/*$(Variable:_SSSHeightMin)*/);
    float heightMax = max(float(/*$(Variable:_SSSHeightMax)*/), heightMin + 1e-3f);
    float elevationMask = smoothstep(heightMin, heightMax, waveHeight);
    float crestMask = elevationMask * saturate(0.65f + 0.35f * length(totalSlope));

    float3 scatterColor = /*$(Variable:_ScatterColor)*/;
    float sssStrength = float(/*$(Variable:_SSSStrength)*/);
    float3 scatterDir = normalize(L_sun + N * 0.55f);
    float backLight = pow(saturate(dot(V, -scatterDir)), 4.0f);
    float rimScatter = saturate(dot(N, L_sun) * 0.5f + 0.5f) * pow(1.0f - NdotV, 2.0f);

    float3 crestSSS = scatterColor * crestMask * (backLight + 0.25f * rimScatter) * sunColor * sunIntensity * sssStrength;

    // 9. Combine Transmitted Sub-Surface Radiance + Surface Reflections
    float3 underwaterTotal = (1.0f - envF) * (refractedBottom + volumeInscatter + crestSSS);
    float3 hdrColor = underwaterTotal + skySpecular + directSpecular;
    float3 ldrColor = ACESFilm(hdrColor);

    // 10. Exponential Distance Z-Fog (matches CSSkybox horizon _FogColor seamlessly)
    float3 fogColor  = /*$(Variable:_FogColor)*/;
    float fogDist    = max(0.0f, dist - float(/*$(Variable:_FogStart)*/));
    float fogDensity = float(/*$(Variable:_FogDensity)*/);
    float fogFactor  = saturate(1.0f - exp(-pow(fogDist * fogDensity, 2.0f)));
    ldrColor = lerp(ldrColor, fogColor, fogFactor);

    ret.colorTarget = float4(ldrColor, 1.0f);

    return ret;
}

/*
Shader Resources:
    Texture _OceanSlopeTextures (as SRV)
*/