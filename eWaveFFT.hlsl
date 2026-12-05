/*$(ShaderResources)*/
#define PONY_PI 3.14159265f
#define TWO_PONY_PI 6.28318531f

static const uint SIZE = 512;
static const uint LOG2_SIZE = 9;

float2 ComplexMult(float2 a, float2 b) {
    return float2(a.x * b.x - a.y * b.y, a.x * b.y + a.y * b.x);
}

// Rotates our spectrum through time.
// Think of it as a stack of papers with spectrumtextures on it, where this moves down the stack
float2 EulerFormula(float x) {
    return float2(cos(x), sin(x));
}

void ButterflyValues(uint step, uint index, out uint2 indicies, out float2 twiddle) {
    uint b = SIZE >> (step + 1);        // Stride for this stage
    uint groupOffset = (index / b) * b; // Offset for this butterfly group
    uint i = (groupOffset + index) % SIZE;
    twiddle.x = cos(-TWO_PONY_PI / SIZE * groupOffset);
    twiddle.y = sin(-TWO_PONY_PI / SIZE * groupOffset);

    indicies = uint2(i, i + b);
}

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


/*

    // invert twiddle.y to invert the fourier transform. Uses a Gigi define rn
    if(Inverse)
        twiddle.y = -twiddle.y;

    #if Inverse
    {
        // Spatial output, Normalize and extract real parts (.x and .z)
        float invN2 = 1.0f / float(SIZE * SIZE);
        _FourierTexture[id.yx] = float2(result.x, result.z) * invN2;
        
    }

    #if Inverse
    {
        //spectral input (float4)
        fftSharedBuffer[0][threadIndex] = _InputTexture[id.xy];
    }
    #else
    {
*/