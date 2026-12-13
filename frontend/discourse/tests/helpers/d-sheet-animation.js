import { settled } from "@ember/test-helpers";
import sinon from "sinon";

export function stubAnimationFrames() {
  const callbacks = new Map();
  let nextId = 1;

  sinon.stub(window, "requestAnimationFrame").callsFake((callback) => {
    const id = nextId++;
    callbacks.set(id, callback);
    return id;
  });
  sinon.stub(window, "cancelAnimationFrame").callsFake((id) => {
    callbacks.delete(id);
  });

  return {
    get size() {
      return callbacks.size;
    },

    flush(timestamp = 0) {
      for (const [id, callback] of [...callbacks]) {
        if (callbacks.delete(id)) {
          callback(timestamp);
        }
      }
    },

    async settle() {
      for (let frame = 0; frame < 10; frame++) {
        await settled();
        if (!callbacks.size) {
          return;
        }
        this.flush(frame);
      }
      throw new Error("Sheet animation frames did not settle");
    },
  };
}

export function sheetDimensions(offsets = [60]) {
  const height = offsets.at(-1);
  const progress = [0, ...offsets.map((offset) => offset / height)];
  return {
    content: { travelAxis: { unitless: height } },
    detentMarkers: offsets.map((offset, index) => ({
      accumulatedOffsets: { travelAxis: { unitless: offset } },
      travelAxis: { unitless: offset - (offsets[index - 1] ?? 0) },
    })),
    exactProgressValueAtDetents: progress,
    progressValueAtDetents: progress.map((exact) => ({ exact })),
    snapOutAccelerator: { travelAxis: { unitless: 10 } },
    view: { travelAxis: { unitless: 100 } },
  };
}
