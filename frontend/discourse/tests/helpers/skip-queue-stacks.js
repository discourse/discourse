export default function skipQueueStacks(backburner) {
  for (const name of ["schedule", "scheduleOnce"]) {
    const original = backburner[name];
    backburner[name] = function (...args) {
      if (typeof args[2] === "string") {
        return original.apply(this, args);
      }

      this.ensureInstance();
      const debug = this.DEBUG;
      this.DEBUG = false;
      try {
        return original.apply(this, args);
      } finally {
        this.DEBUG = debug;
      }
    };
  }
}
