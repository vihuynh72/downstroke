#if MLX
// Adapted from mlx-audio-swift 0.2.2, Copyright (c) 2025 Prince Canuma, MIT License.
// https://github.com/Blaizzy/mlx-audio-swift, Sources/MLXAudioSTT/Models/CohereTranscribe2
// Changed: written out for this one model in 4 bits and for one sound at a time. Without word times and other languages.
import DictationKit
import FluidAudio
import Foundation
import MLX

/// Cohere Transcribe 2. The encoder listens to the whole sound, then the decoder writes one piece of a word after the other.
struct Transcriber {
    private let encoder: Encoder
    private let decoder: Decoder
    /// The bytes of every piece of a word. Marks, such as the one for the language, have none.
    private let words: [[UInt8]]

    init(weights: URL, words: URL) throws {
        // Nothing is read from the disk yet. Each weight comes into memory when it is needed first.
        let model = Weights(all: try loadArrays(url: weights), place: "model.")
        (encoder, decoder) = (try Encoder(model["encoder"]), try Decoder(model["decoder"]))

        struct Book: Decodable {
            struct Model: Decodable { let vocab: [String: Int] }
            let model: Model
        }
        var bytes = [[UInt8]](repeating: [], count: 16_384)
        for (word, id) in try JSONDecoder().decode(Book.self, from: Data(contentsOf: words)).model.vocab where id > 254 {
            // Single bytes come first, for letters that are in no word it knows.
            bytes[id] = id < 511 ? [UInt8(id - 255)] : Array(word.replacing("▁", with: " ").utf8)
        }
        self.words = bytes
    }

    /// What is said in up to 35 seconds, and how likely nobody speaks at all, from 0 to 1. Everything it notes down meanwhile is gone
    /// when it returns, also when the task is cancelled.
    func write(_ sound: [Float]) throws -> (text: String, silence: Float) {
        // It writes this when it hears nobody.
        let nothing: Int32 = 13_764, end = 3
        // From nothing: transcribe, with punctuation, without "um", in English.
        let prompt: [Int32] = [nothing, 7, 4, 5, 222, 62]
        // Nobody says more than nine pieces a second, so it cannot go on for ever.
        let most = 16 + 10 * sound.count / VoiceMeter.sampleRate

        var memory = decoder.remember(try encoder(sound)), pieces: [Int] = []
        let first = decoder.next(after: MLXArray(prompt), &memory)
        let silence = softmax(first.asType(.float32), axis: -1)[0, Int(nothing)]
        var piece = argMax(first, axis: -1)
        asyncEval(piece, silence)
        while pieces.count < most {
            try Task.checkCancellation()
            // The GPU goes on with the next piece while this one is looked at.
            let next = argMax(decoder.next(after: piece, &memory), axis: -1)
            asyncEval(next)
            let id = piece.item(Int.self)
            if id == end { break }
            pieces.append(id)
            piece = next
        }
        let text = String(decoding: pieces.flatMap { words[$0] }, as: UTF8.self)
        return (text.trimmingCharacters(in: .whitespaces), silence.item(Float.self))
    }
}

/// What the model has learned, under the names that it has in the file.
private struct Weights {
    let all: [String: MLXArray], place: String

    subscript(_ part: String) -> Weights { Weights(all: all, place: place + part + ".") }

    func callAsFunction(_ name: String = "weight") throws -> MLXArray {
        guard let array = all[place + name] else { throw HearingError("\(place + name) is missing") }
        return array
    }

    var withBias: (weight: MLXArray, bias: MLXArray) { get throws { (try self(), try self("bias")) } }
}

private let epsilon: Float = 2.44140625e-10

private func norm(_ x: MLXArray, _ weight: MLXArray) -> MLXArray { MLXFast.rmsNorm(x, weight: weight, eps: epsilon) }

/// Lets through of `x` what the gate says. As one piece of work for the GPU it takes a tenth less time.
private let gated: @Sendable (MLXArray, MLXArray) -> MLXArray = compile(shapeless: true) { x, gate in x * sigmoid(gate) }
private func silu(_ x: MLXArray) -> MLXArray { gated(x, x) }

/// A matrix in 4 bits.
private struct Matrix {
    let weight, scales, biases: MLXArray
    let bias: MLXArray?

    init(_ weights: Weights) throws {
        (weight, scales, biases, bias) = (try weights(), try weights("scales"), try weights("biases"), try? weights("bias"))
    }

    func callAsFunction(_ x: MLXArray) -> MLXArray {
        let y = quantizedMM(x, weight, scales: scales, biases: biases, groupSize: 64, bits: 4)
        return bias.map { y + $0 } ?? y
    }
}

private struct FeedForward {
    let gate, up, down: Matrix

    init(_ weights: Weights) throws {
        (gate, up, down) = (try Matrix(weights["gate_proj"]), try Matrix(weights["up_proj"]), try Matrix(weights["down_proj"]))
    }

    func callAsFunction(_ x: MLXArray) -> MLXArray { down(silu(gate(x)) * up(x)) }
}

private struct Attention {
    let query, key, value, out: Matrix
    let queryNorm, keyNorm: MLXArray
    /// The size of one head.
    var size: Int { queryNorm.size }

    init(_ weights: Weights) throws {
        (query, key) = (try Matrix(weights["q_proj"]), try Matrix(weights["k_proj"]))
        (value, out) = (try Matrix(weights["v_proj"]), try Matrix(weights["o_proj"]))
        (queryNorm, keyNorm) = (try weights["q_norm"](), try weights["k_norm"]())
    }

    func queries(_ x: MLXArray) -> MLXArray { norm(query(x).reshaped(1, -1, 8, size), queryNorm).transposed(0, 2, 1, 3) }

    func keysAndValues(_ x: MLXArray) -> (MLXArray, MLXArray) {
        let (k, v) = (key(x), value(x)), heads = k.dim(2) / size
        return (norm(k.reshaped(1, -1, heads, size), keyNorm).transposed(0, 2, 1, 3), v.reshaped(1, -1, heads, size).transposed(0, 2, 1, 3))
    }

    /// Turns what stands at a place in a way that tells how far apart two places are.
    func placed(_ x: MLXArray, from offset: Int = 0) -> MLXArray {
        MLXFast.RoPE(x, dimensions: size, traditional: false, base: 10_000, scale: 1, offset: offset)
    }

    func callAsFunction(_ q: MLXArray, _ k: MLXArray, _ v: MLXArray, mask: MLXFast.ScaledDotProductAttentionMaskMode = .none) -> MLXArray {
        let y = MLXFast.scaledDotProductAttention(queries: q, keys: k, values: v, scale: pow(Float(size), -0.5), mask: mask)
        return out(y.transposed(0, 2, 1, 3).reshaped(1, q.dim(2), -1))
    }
}

/// What is said, as a thousand numbers for every 80 ms.
private struct Encoder {
    private let layers: [Layer]
    private let first: [(weight: MLXArray, bias: MLXArray)]
    private let project: Matrix, spectrum = CohereMelSpectrogram()
    private let outNorm: MLXArray

    init(_ weights: Weights) throws {
        layers = try (0..<48).map { try Layer(weights["layers.\($0)"]) }
        first = try [0, 2, 3, 5, 6].map { try weights["subsampler.layers.\($0)"].withBias }
        (project, outNorm) = (try Matrix(weights["subsampler.linear"]), try weights["out_norm"]())
    }

    func callAsFunction(_ sound: [Float]) throws -> MLXArray {
        let heard = spectrum.compute(audio: sound), frames = heard.validFrames
        var x = MLXArray(heard.mel.flatMap { $0[..<frames] }, [128, frames]).T.reshaped(1, frames, 128, 1).asType(.bfloat16)
        for (weight, bias) in first {
            // Three times it takes two moments together.
            let isPointwise = weight.dim(1) == 1
            x = conv2d(x, weight, stride: isPointwise ? 1 : 2, padding: isPointwise ? 0 : 1, groups: x.dim(3) / weight.dim(3)) + bias
            if isPointwise || x.dim(1) == (frames + 1) / 2 { x = silu(x) }
        }
        x = project(x.transposed(0, 1, 3, 2).reshaped(1, x.dim(1), -1))
        // Six layers at a time, and the next six are ready when the GPU is done with the last. All at once could not be stopped, and the
        // next reading would wait for it.
        var last = x
        for (index, layer) in layers.enumerated() {
            x = layer(x)
            guard index % 6 == 5 else { continue }
            asyncEval(x)
            last.eval()
            last = x
            try Task.checkCancellation()
        }
        return norm(x, outNorm)
    }

    private struct Layer {
        let forward1, forward2: FeedForward
        let attention: Attention
        let convolution: Convolution
        let forwardNorm1, forwardNorm2, attentionNorm, convolutionNorm: MLXArray

        init(_ weights: Weights) throws {
            (forward1, forward2) = (try FeedForward(weights["feed_forward1"]), try FeedForward(weights["feed_forward2"]))
            (attention, convolution) = (try Attention(weights["self_attn"]), try Convolution(weights["conv"]))
            (forwardNorm1, forwardNorm2) = (try weights["norm_feed_forward1"](), try weights["norm_feed_forward2"]())
            (attentionNorm, convolutionNorm) = (try weights["norm_self_att"](), try weights["norm_conv"]())
        }

        func callAsFunction(_ x: MLXArray) -> MLXArray {
            var x = x + 0.5 * forward1(norm(x, forwardNorm1))
            let y = norm(x, attentionNorm), (k, v) = attention.keysAndValues(y)
            x = x + attention(attention.placed(attention.queries(y)), attention.placed(k), v)
            x = x + convolution(norm(x, convolutionNorm))
            return x + 0.5 * forward2(norm(x, forwardNorm2))
        }
    }

    private struct Convolution {
        private(set) var wide, narrow: (weight: MLXArray, bias: MLXArray)
        let deep: (weight: MLXArray, bias: MLXArray)

        init(_ weights: Weights) throws {
            // These two look at one moment at a time, which is a product of matrices, and that is faster.
            (wide, narrow) = (try weights["pointwise_conv1"].withBias, try weights["pointwise_conv2"].withBias)
            (wide.weight, narrow.weight) = (wide.weight.squeezed(axis: 1).T, narrow.weight.squeezed(axis: 1).T)
            // The norm behind the third only multiplies and adds, so it goes into the weights.
            let (weight, bias) = try weights["depthwise_conv"].withBias, norm = weights["norm"], (factor, offset) = try norm.withBias
            let scale = factor * rsqrt(try norm("running_var").asType(.float32) + 1e-5), mean = try norm("running_mean").asType(.float32)
            deep = ((weight * scale.reshaped(-1, 1, 1)).asType(.bfloat16), ((bias - mean) * scale + offset).asType(.bfloat16))
        }

        func callAsFunction(_ x: MLXArray) -> MLXArray {
            let parts = split(addMM(wide.bias, x, wide.weight), parts: 2, axis: -1)
            let y = conv1d(gated(parts[0], parts[1]), deep.weight, padding: 4, groups: deep.weight.dim(0)) + deep.bias
            return addMM(narrow.bias, silu(y), narrow.weight)
        }
    }
}

private struct Decoder {
    /// What the decoder has heard and written so far, layer by layer.
    struct Memory {
        var heard: [(MLXArray, MLXArray)]
        var written: [(MLXArray, MLXArray)] = []
        var count = 0
    }

    private let layers: [Layer]
    private let words, project: Matrix
    private let outNorm: MLXArray

    init(_ weights: Weights) throws {
        layers = try (0..<8).map { try Layer(weights["layers.\($0)"]) }
        (words, project, outNorm) = (try Matrix(weights["embed_tokens"]), try Matrix(weights["proj"]), try weights["norm"]())
    }

    func remember(_ heard: MLXArray) -> Memory {
        let x = project(heard)
        return Memory(heard: layers.map { $0.listen.keysAndValues(x) })
    }

    /// How well each piece fits after the ones in `ids`.
    func next(after ids: MLXArray, _ memory: inout Memory) -> MLXArray {
        var x = dequantized(words.weight[ids], scales: words.scales[ids], biases: words.biases[ids], groupSize: 64, bits: 4).reshaped(1, -1, 1024)
        let isFirst = memory.written.isEmpty
        for (index, layer) in layers.enumerated() {
            let y = norm(x, layer.recallNorm), recall = layer.recall
            var (k, v) = recall.keysAndValues(y)
            k = recall.placed(k, from: memory.count)
            if isFirst {
                memory.written.append((k, v))
            } else {
                (k, v) = (concatenated([memory.written[index].0, k], axis: 2), concatenated([memory.written[index].1, v], axis: 2))
                memory.written[index] = (k, v)
            }
            x = x + recall(recall.placed(recall.queries(y), from: memory.count), k, v, mask: isFirst ? .causal : .none)
            x = x + layer.listen(layer.listen.queries(norm(x, layer.listenNorm)), memory.heard[index].0, memory.heard[index].1)
            x = x + layer.forward(norm(x, layer.forwardNorm))
        }
        memory.count += ids.size
        return words(norm(x[0..., -1, 0...], outNorm))
    }

    private struct Layer {
        let recall, listen: Attention
        let forward: FeedForward
        let recallNorm, listenNorm, forwardNorm: MLXArray

        init(_ weights: Weights) throws {
            (recall, listen) = (try Attention(weights["self_attn"]), try Attention(weights["encoder_attn"]))
            (forward, recallNorm) = (try FeedForward(weights["mlp"]), try weights["input_layernorm"]())
            (listenNorm, forwardNorm) = (try weights["post_attention_layernorm"](), try weights["final_layernorm"]())
        }
    }
}
#endif
