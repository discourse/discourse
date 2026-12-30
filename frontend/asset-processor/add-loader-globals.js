export const LOADER_GLOBALS = [
  "require",
  "requirejs",
  "requireModule",
  "define",
];

// Binds free references to the AMD loader globals to deprecating wrappers.
export default function (babel) {
  const { types: t } = babel;

  return {
    pre(file) {
      const used = LOADER_GLOBALS.filter((name) => file.scope.hasGlobal(name));

      if (used.length > 0) {
        file.path.node.body.unshift(
          t.importDeclaration(
            used.map((name) =>
              t.importSpecifier(t.identifier(name), t.identifier(name))
            ),
            t.stringLiteral("virtual:loader-globals")
          )
        );
        file.scope.crawl();
      }
    },
  };
}
