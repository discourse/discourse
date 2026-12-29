export default import.meta.glob(
  ["./**/*-test.{gjs,js,ts,gts}", "!./helpers/**"],
  { eager: true, import: "default" }
);
