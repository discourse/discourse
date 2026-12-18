const { execFileSync } = require("node:child_process");
const { existsSync, readFileSync } = require("node:fs");

const clock = execFileSync("getconf", ["CLK_TCK"], { encoding: "utf8" }).trim();
const stats = readFileSync("/proc/stat", "utf8").split("\n");
console.log("CI clock", clock);
console.log(stats[0]);
console.log("CI CPUs", stats.filter((line) => /^cpu\d+ /.test(line)).length);
for (const file of ["cpu.stat", "memory.peak"]) {
  const path = `/sys/fs/cgroup/${file}`;
  if (existsSync(path)) {
    console.log(readFileSync(path, "utf8").trim());
  }
}
