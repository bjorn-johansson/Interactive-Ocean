/*$(ShaderResources)*/
#include "eWave.hlsli"
groupshared float4 fftSharedBuffer[2][SIZE];

/*$(_compute:CSVerticalIFFT)*/(uint3 DTid : SV_DispatchThreadID)
{
	uint threadIndex = DTid.x;

    fftSharedBuffer[0][threadIndex] = _FourierTexture[DTid.yx];
    GroupMemoryBarrierWithGroupSync();

    bool flag = false;
    [unroll]
    for (uint step = 0; step < LOG2_SIZE; ++step)
    {
        uint2 inputIndices;
        float2 twiddle;
        ButterflyValuesInverse(step, threadIndex, inputIndices, twiddle);

        float4 vec = fftSharedBuffer[uint(flag)][inputIndices.y];
        fftSharedBuffer[uint(!flag)][threadIndex] = fftSharedBuffer[uint(flag)][inputIndices.x]
            + float4(ComplexMult(twiddle, vec.xy), ComplexMult(twiddle, vec.zw));

        flag = !flag;
        GroupMemoryBarrierWithGroupSync();
    }

	float4 result = fftSharedBuffer[uint(flag)][threadIndex];
    float invN2 = 1.0f / float(SIZE * SIZE);

    // Normalize and extract spatial real parts (.x = height, .z = velocity potential)
    _OutputTexture[DTid.yx] = result.xz * invN2;
}
