/*$(ShaderResources)*/
#include "eWave.hlsli"
groupshared float4 fftSharedBuffer[2][SIZE];

/*$(_compute:CSHorizontalFFT)*/(uint3 id : SV_DispatchThreadID)
{
    uint threadIndex = id.x;

    //spatial input
    float2 hv = _InputTexture[id.xy];

    fftSharedBuffer[0][threadIndex] = float4(hv.x, 0.0f, hv.y, 0.0f);

    // barrier to ensure threads are synced and to avoid RAW dependencies. it ensures:
    //  all writes to shared memory are completed in current thread.
    //  all threads in this group have executed everything to this point. (including the above)
    GroupMemoryBarrierWithGroupSync();

    bool flag = false; // flip between writing height and velocity
    [unroll]
    for (uint step = 0; step < LOG2_SIZE; ++step)
    {
        uint2 inputIndices;
        float2 twiddle;
        ButterflyValues(step, threadIndex, inputIndices, twiddle);

        float4 vec = fftSharedBuffer[uint(flag)][inputIndices.y];
        fftSharedBuffer[uint(!flag)][threadIndex] = fftSharedBuffer[uint(flag)][inputIndices.x]
            + float4(ComplexMult(twiddle, vec.xy), ComplexMult(twiddle, vec.zw));

        flag = !flag;
        GroupMemoryBarrierWithGroupSync();
    }

    _FourierTexture[id.xy] = fftSharedBuffer[uint(flag)][threadIndex];
}

/*$(_compute:CSVerticalFFT)*/(uint3 id : SV_DispatchThreadID)
{
    uint threadIndex = id.x;

    fftSharedBuffer[0][threadIndex] = _FourierTexture[id.yx];
    GroupMemoryBarrierWithGroupSync();

    bool flag = false;
    [unroll]
    for (uint step = 0; step < LOG2_SIZE; ++step)
    {
        uint2 inputIndices;
        float2 twiddle;
        ButterflyValues(step, threadIndex, inputIndices, twiddle);

        float4 vec = fftSharedBuffer[uint(flag)][inputIndices.y];
        fftSharedBuffer[uint(!flag)][threadIndex] = fftSharedBuffer[uint(flag)][inputIndices.x]
            + float4(ComplexMult(twiddle, vec.xy), ComplexMult(twiddle, vec.zw));

        flag = !flag;
        GroupMemoryBarrierWithGroupSync();
    }

    float4 result = fftSharedBuffer[uint(flag)][threadIndex];

    //Spectral output .xy = h_tilde, .zw = v_tilde
    _FourierTexture[id.yx] = result;

}

/*
Shader Resources:
	Texture _InputTexture (as SRV)
	Texture _FourierTexture (as UAV)
*/
