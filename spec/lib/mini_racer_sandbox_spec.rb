# frozen_string_literal: true

RSpec.describe MiniRacerSandbox do
  it "enables V8 linear-time regexp fallback for excessive backtracking" do
    ctx = MiniRacer::Context.new(timeout: 1_000)
    started_at = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    result = ctx.eval("/(a+)+$/.test('#{"a" * 40}!')")
    elapsed = Process.clock_gettime(Process::CLOCK_MONOTONIC) - started_at

    expect(result).to eq(false)
    expect(elapsed).to be < 1
  ensure
    ctx&.dispose
  end

  describe ".harden_globals" do
    it "removes off-heap buffer, typed array, and WebAssembly globals by default" do
      ctx = MiniRacer::Context.new(timeout: 1_000, max_memory: 10_000_000)
      described_class.harden_globals(ctx)

      expect(ctx.eval("typeof ArrayBuffer")).to eq("undefined")
      expect(ctx.eval("typeof SharedArrayBuffer")).to eq("undefined")
      expect(ctx.eval("typeof DataView")).to eq("undefined")
      expect(ctx.eval("typeof Uint8Array")).to eq("undefined")
      expect(ctx.eval("typeof WebAssembly")).to eq("undefined")
    ensure
      ctx&.dispose
    end

    it "bounds ArrayBuffer and Uint8Array allocations accurately when keep_uint8_array is true" do
      ctx = MiniRacer::Context.new(timeout: 1_000, max_memory: 10_000_000)
      described_class.harden_globals(ctx, keep_uint8_array: true, max_array_buffer_bytes: 1024)

      expect(ctx.eval("typeof WebAssembly")).to eq("undefined")
      expect(ctx.eval("typeof SharedArrayBuffer")).to eq("undefined")
      expect(ctx.eval("new Uint8Array([1, 2, 3]) instanceof Uint8Array")).to eq(true)

      expect { ctx.eval("new Uint8Array(2048)") }.to raise_error(
        MiniRacer::RuntimeError,
        /ArrayBuffer allocation exceeds memory limit/,
      )
      expect { ctx.eval("new ArrayBuffer(2048)") }.to raise_error(
        MiniRacer::RuntimeError,
        /ArrayBuffer allocation exceeds memory limit/,
      )
      expect { ctx.eval("const b = new Uint8Array(16); new b.constructor(2048)") }.to raise_error(
        MiniRacer::RuntimeError,
        /ArrayBuffer allocation exceeds memory limit/,
      )
      expect { ctx.eval("new (Uint8Array[Symbol.species])(2048)") }.to raise_error(
        MiniRacer::RuntimeError,
        /ArrayBuffer allocation exceeds memory limit/,
      )
      expect(
        ctx.eval("let n = 0; new ArrayBuffer({ valueOf() { return n++ ? 2048 : 1; } }).byteLength"),
      ).to eq(1)
      expect {
        ctx.eval("new Uint8Array(Object.setPrototypeOf({ length: 2048 }, ArrayBuffer.prototype))")
      }.to raise_error(MiniRacer::RuntimeError, /ArrayBuffer allocation exceeds memory limit/)
      expect {
        ctx.eval("const a = new Uint8Array(400); a.toReversed(); a.toSorted(); a.with(0, 1)")
      }.to raise_error(MiniRacer::RuntimeError, /ArrayBuffer allocation exceeds memory limit/)
    ensure
      ctx&.dispose
    end

    it "resists prototype getter, intrinsic tampering, constructor override, and iterator hook bypasses" do
      ctx = MiniRacer::Context.new(timeout: 1_000, max_memory: 10_000_000)
      described_class.harden_globals(ctx, keep_uint8_array: true, max_array_buffer_bytes: 1024)

      expect { ctx.eval(<<~JS) }.to raise_error(
          Object.defineProperty(Object.prototype, "__leak", { get() { return this; } });
          new (Uint8Array.__leak)(2048);
        JS
        MiniRacer::RuntimeError,
        /ArrayBuffer allocation exceeds memory limit/,
      )

      expect { ctx.eval(<<~JS) }.to raise_error(
          const u = new Uint8Array(600);
          Object.defineProperty(u, "constructor", { value: undefined });
          u.slice();
        JS
        MiniRacer::RuntimeError,
        /ArrayBuffer allocation exceeds memory limit/,
      )

      expect { ctx.eval(<<~JS) }.to raise_error(
          const u2 = new Uint8Array(400);
          Object.defineProperty(u2, "constructor", { value: undefined });
          u2.map((x) => x);
        JS
        MiniRacer::RuntimeError,
        /ArrayBuffer allocation exceeds memory limit/,
      )

      expect { ctx.eval(<<~JS) }.to raise_error(
          let c = 0;
          Number = function(v) { return c++ % 2 === 0 ? 0 : 2048; };
          new Uint8Array(2048);
        JS
        MiniRacer::RuntimeError,
        /ArrayBuffer allocation exceeds memory limit/,
      )

      expect { ctx.eval(<<~JS) }.not_to raise_error
          const proto = Object.getPrototypeOf([][Symbol.iterator]());
          let steps = 0;
          proto.next = function() {
            return steps++ < 2048 ? { value: 1, done: false } : { done: true };
          };
          Uint8Array.from({ length: 1 });
        JS
      expect(ctx.eval("Uint8Array.from({ length: 1 }).byteLength")).to eq(1)

      ctx2 = MiniRacer::Context.new(timeout: 1_000, max_memory: 10_000_000)
      described_class.harden_globals(ctx2, keep_uint8_array: true, max_array_buffer_bytes: 1024)

      expect(ctx2.eval(<<~JS)).to be_nil
        var leaked = null;
        Uint8Array.of({
          valueOf: function f() {
            try {
              leaked = f.caller;
            } catch {}
            return 0;
          },
        });
        leaked;
      JS

      expect(ctx2.eval(<<~JS)).to eq(1)
        Object.defineProperty(Array.prototype, 1, {
          set() {
            this[0] = 2048;
          },
          configurable: true,
        });
        const ab = new ArrayBuffer(1, { maxByteLength: 1 });
        delete Array.prototype[1];
        ab.byteLength;
      JS

      expect(ctx2.eval(<<~JS)).to eq(0)
        let speciesCalls = 0;
        class SubUint8 extends Uint8Array {
          static get [Symbol.species]() {
            speciesCalls += 1;
            return SubUint8;
          }
        }
        const sub = new SubUint8(4);
        sub.slice(0, 2);
        speciesCalls;
      JS
    ensure
      ctx&.dispose
      ctx2&.dispose
    end

    it "charges slice and resizable buffer operations once" do
      ctx1 = MiniRacer::Context.new(timeout: 1_000, max_memory: 10_000_000)
      described_class.harden_globals(ctx1, keep_uint8_array: true, max_array_buffer_bytes: 1024)
      expect(ctx1.eval("new Uint8Array(600).slice(0, 1).byteLength")).to eq(1)

      ctx2 = MiniRacer::Context.new(timeout: 1_000, max_memory: 10_000_000)
      described_class.harden_globals(ctx2, keep_uint8_array: true, max_array_buffer_bytes: 1024)
      expect(ctx2.eval("new ArrayBuffer(400).slice(0).byteLength")).to eq(400)

      ctx3 = MiniRacer::Context.new(timeout: 1_000, max_memory: 10_000_000)
      described_class.harden_globals(ctx3, keep_uint8_array: true, max_array_buffer_bytes: 1024)
      expect(
        ctx3.eval(
          "const b = new ArrayBuffer(0, { maxByteLength: 1024 }); b.resize(512); b.byteLength",
        ),
      ).to eq(512)
    ensure
      ctx1&.dispose
      ctx2&.dispose
      ctx3&.dispose
    end
  end

  describe ".safe_eval" do
    it "rejects shared reference graphs, cycles, bypass attempts, and oversized strings" do
      ctx = MiniRacer::Context.new(timeout: 1_000, max_memory: 10_000_000)
      described_class.harden_globals(ctx, keep_uint8_array: true, max_array_buffer_bytes: 1_000_000)
      described_class.install_safe_eval(
        ctx,
        max_result_bytes: 1_000_000,
        max_result_nodes: 200,
        max_result_depth: 10,
      )

      expect(described_class.safe_eval(ctx, "({ ok: true, list: [1, 2, 3] })")).to eq(
        "ok" => true,
        "list" => [1, 2, 3],
      )
      expect(described_class.safe_eval(ctx, "(() => {})")).to be_a(MiniRacer::JavaScriptFunction)
      expect(described_class.safe_eval(ctx, "new Uint8Array(512 * 1024)").bytesize).to eq(
        512 * 1024,
      )
      ctx_small = MiniRacer::Context.new(timeout: 1_000, max_memory: 10_000_000)
      described_class.harden_globals(
        ctx_small,
        keep_uint8_array: true,
        max_array_buffer_bytes: 1_000_000,
      )
      described_class.install_safe_eval(ctx_small, max_result_bytes: 1024)
      expect {
        described_class.safe_eval(ctx_small, "new Uint8Array(new ArrayBuffer(2048), 0, 1)")
      }.to raise_error(MiniRacer::RuntimeError, /maximum allowed size/)
      ctx_small.dispose
      expect { described_class.safe_eval(ctx, "function {") }.to raise_error(MiniRacer::ParseError)

      expect {
        described_class.safe_eval(ctx, "let a = ['x']; for (let i = 0; i < 20; i++) a = [a, a]; a")
      }.to raise_error(MiniRacer::RuntimeError, /maximum/)

      expect {
        described_class.safe_eval(
          ctx,
          "let b = Array(10).fill('x'); for (let i = 0; i < 4; i++) b = Array(5).fill(b); b",
        )
      }.to raise_error(MiniRacer::RuntimeError, /maximum allowed node count/)

      expect {
        described_class.safe_eval(
          ctx,
          "let d = ['x']; for (let i = 0; i < 12; i++) d = [d, d]; const o = Object.create(Date.prototype); o.a = d; o",
        )
      }.to raise_error(MiniRacer::RuntimeError, /maximum/)

      expect {
        described_class.safe_eval(
          ctx,
          "let u = ['x']; for (let i = 0; i < 12; i++) u = [u, u]; const o = Object.create(Uint8Array.prototype); o.byteLength = 1; o.a = u; o",
        )
      }.to raise_error(MiniRacer::RuntimeError, /maximum/)

      expect { described_class.safe_eval(ctx, <<~JS) }.to raise_error(
            const evilLen = { valueOf() { return 0; }, payload: "x".repeat(1000) };
            new Proxy([], { get(t, p) { return p === "length" ? evilLen : t[p]; } });
          JS
        MiniRacer::RuntimeError,
        /maximum/,
      )

      expect {
        described_class.safe_eval(
          ctx,
          "let g = ['x']; for (let i = 0; i < 12; i++) g = [g, g]; Array = function() { return g; }; []",
        )
      }.not_to raise_error
      expect(described_class.safe_eval(ctx, "[]")).to eq([])

      expect { described_class.safe_eval(ctx, "let a = {}; a.self = a; a") }.to raise_error(
        MiniRacer::RuntimeError,
        /maximum nesting depth/,
      )

      expect { described_class.safe_eval(ctx, "'x'.repeat(600000)") }.to raise_error(
        MiniRacer::RuntimeError,
        /maximum allowed size/,
      )

      expect {
        described_class.safe_eval(
          ctx,
          "BigInt.prototype.toString = () => ({ length: NaN }); [1n, 'x'.repeat(600000)];",
        )
      }.to raise_error(MiniRacer::RuntimeError, /maximum allowed size/)
    ensure
      ctx&.dispose
    end
  end
end
