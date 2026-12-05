// Unnamed technique, shader CSComputeDisturbance
/*$(ShaderResources)*/

//based on Tessendorfs eWave implementation described in https://jtessen.people.clemson.edu/reports/papers_files/simdoc.pdf






/*

TODO:
fix dt usage
add trim / boundary condition
consider if horizontal disp is worth it.
consider if normals should be FFTd, they seem pretty meh.
might be an artifact of the texture resolution rather than forward diff though

*/











/*$(_compute:CSAddDisturbance)*/(uint2 id : SV_DispatchThreadID)
{

	float eWaveSimSize = float(/*$(Variable:_EWaveSimSize)*/);
    float dt = float(/*$(Variable:iTimeDelta)*/);
    dt = min(dt, 0.0333f);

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

    // Map texel center [0, 1] to world XZ centered at origin
    float2 simUV   = (float2(id) + 0.5f) / float2(512, 512);
    float2 worldXZ = (simUV - 0.5f) * eWaveSimSize;

    const float O = saturate(_OcclusionMap[id].x);
    float2 hv      = _DisturbanceTexture[id].xy; //height / velocity potential
    float height   = hv.x;
    float velocity = hv.y;

    //eq 74, Suppress existing eWave height inside occluded areas
    height = O * height;

    //eq 75, sources, could potentially use a separate map from occluders.
    float Sh = (1.0f - O) * float(/*$(Variable:_OcclusionMapSourceScalar)*/);
    height += Sh * dt;

    //ambient waves from the ocean sim
    float hA = 0.0f;
    [unroll]
    for (int i = 0; i < 4; ++i)
    {
        if (!useLayer[i])
            continue;

        float2 uv = worldXZ / layerSimulationSizes[i];
        float w   = (float(i) + 0.5f) / 4.0f;
        hA += _OceanDisplacementTextures.SampleLevel(LinearWrap, float3(uv, w), 0).y;
    }

    //eq 77 have waves propagate back out of obstruction
    height -= hA * (1 - O);

    _DisturbanceTexture[id] = float2(height, velocity);
}

/*
Shader Resources:
	Texture _DisturbanceTexture (as UAV)
	Texture _OcclusionMap (as SRV)
	Texture _OceanDisplacementTextures (as SRV)
*/
