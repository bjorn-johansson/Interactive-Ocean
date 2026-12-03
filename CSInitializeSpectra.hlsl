// Unnamed technique, shader CSInitializeSpectra
/*$(ShaderResources)*/

/*$(_compute:main)*/(uint3 DTid : SV_DispatchThreadID)
{

    struct LayerParams
    {
        int resolution;
        int tiles;
        float fetch;
        float windSpeed;
    };
    LayerParams layerParams[4];
    layerParams[0].resolution = /*$(Variable:Resolution1)*/;
    layerParams[1].resolution = /*$(Variable:Resolution2)*/;
    layerParams[2].resolution = /*$(Variable:Resolution3)*/;
    layerParams[3].resolution = /*$(Variable:Resolution4)*/;

    layerParams[0].tiles = /*$(Variable:Tiles1)*/;
	layerParams[1].tiles = /*$(Variable:Tiles2)*/;
    layerParams[2].tiles = /*$(Variable:Tiles3)*/;
    layerParams[3].tiles = /*$(Variable:Tiles4)*/;

    layerParams[0].fetch = /*$(Variable:Fetch1)*/;
    layerParams[1].fetch = /*$(Variable:Fetch2)*/;
    layerParams[2].fetch = /*$(Variable:Fetch3)*/;
    layerParams[3].fetch = /*$(Variable:Fetch4)*/;

    layerParams[0].windSpeed = /*$(Variable:WindSpeed1)*/;
    layerParams[1].windSpeed = /*$(Variable:WindSpeed2)*/;
    layerParams[2].windSpeed = /*$(Variable:WindSpeed3)*/;
    layerParams[3].windSpeed = /*$(Variable:WindSpeed4)*/;


    Struct_Spectrum spectra[4];
    spectra[0].scale = /*$(Variable:Scale1)*/ / 1000.f;
    spectra[1].scale = /*$(Variable:Scale2)*/ / 1000.f;
    spectra[2].scale = /*$(Variable:Scale3)*/ / 1000.f;
    spectra[3].scale = /*$(Variable:Scale4)*/ / 1000.f;

    spectra[0].angle = /*$(Variable:Angle1)*/;
    spectra[1].angle = /*$(Variable:Angle2)*/;
    spectra[2].angle = /*$(Variable:Angle3)*/;
    spectra[3].angle = /*$(Variable:Angle4)*/;

    spectra[0].spreadBlend = /*$(Variable:SpreadBlend1)*/;
    spectra[1].spreadBlend = /*$(Variable:SpreadBlend2)*/;
    spectra[2].spreadBlend = /*$(Variable:SpreadBlend3)*/;
    spectra[3].spreadBlend = /*$(Variable:SpreadBlend4)*/;

    spectra[0].swell = /*$(Variable:Swell1)*/;
    spectra[1].swell = /*$(Variable:Swell2)*/;
    spectra[2].swell = /*$(Variable:Swell3)*/;
    spectra[3].swell = /*$(Variable:Swell4)*/;

    spectra[0].peakOmega = /*$(Variable:PeakOmega1)*/;
    spectra[1].peakOmega = /*$(Variable:PeakOmega2)*/;
    spectra[2].peakOmega = /*$(Variable:PeakOmega3)*/;
    spectra[3].peakOmega = /*$(Variable:PeakOmega4)*/;

    spectra[0].gamma = /*$(Variable:Gamma1)*/;
    spectra[1].gamma = /*$(Variable:Gamma2)*/;
    spectra[2].gamma = /*$(Variable:Gamma3)*/;
    spectra[3].gamma = /*$(Variable:Gamma4)*/;

    spectra[0].fadeSmallWaves = /*$(Variable:FadeSmallWaves1)*/;
    spectra[1].fadeSmallWaves = /*$(Variable:FadeSmallWaves2)*/;
    spectra[2].fadeSmallWaves = /*$(Variable:FadeSmallWaves3)*/;
    spectra[3].fadeSmallWaves = /*$(Variable:FadeSmallWaves4)*/;

    // constants and functions from JONSWAP experiment metrics found at https://wikiwaves.org/Ocean-Wave_Spectra
    for (int i = 0; i < 4; i++)
    {
        float ws = layerParams[i].windSpeed;
        float f = layerParams[i].fetch;

        spectra[i].alpha = 0.076f * pow(ws * ws / (/*$(Variable:_Gravity)*/ * f), 0.022f);
        spectra[i].peakOmega = pow(/*$(Variable:_Gravity)*/ * /*$(Variable:_Gravity)*/ / (ws * f), 0.33f);
        _Spectra[i] = spectra[i];
    }

}

/*
Shader Resources:
	Buffer _Spectra (as UAV)
*/
