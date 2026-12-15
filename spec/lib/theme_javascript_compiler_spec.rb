# frozen_string_literal: true

RSpec.describe ThemeJavascriptCompiler do
  let(:compiler) { ThemeJavascriptCompiler.new(1, "marks", minify: false) }

  describe "connector module names" do
    it "registers connectors in a `templates` directory without the `templates` segment" do
      compiler.append_tree(
        {
          "templates/connectors/outlet/blah-1.js" => "export default {};",
          "discourse/templates/connectors/outlet/blah-2.gjs" => "<template>Hello</template>",
        },
      )
      expect(compiler.content).to include('"connectors/outlet/blah-1":')
      expect(compiler.content).to include('"discourse/connectors/outlet/blah-2":')
      expect(compiler.error).to be_nil
    end
  end

  describe "error handling" do
    it "handles syntax errors in ember templates" do
      compiler.append_tree({ "sometemplate.gjs" => "<template>{{invalidtemplate</template>" })
      expect(compiler.content).to include("Parse error on line 1")
    end
  end

  describe "#append_tree" do
    it "can handle multiple modules" do
      compiler.append_tree(
        {
          "discourse/initializers/my-initializer.js" => <<~JS,
            import MyComponent from "../components/mycomponent";

            export default {
              name: "my-initializer",
              initialize() {
                console.log("my-initializer", MyComponent);
              },
            };
          JS
          "discourse/components/mycomponent.js" => <<~JS,
            import Component from "@glimmer/component";
            export default class MyComponent extends Component {}
          JS
        },
      )
      expect(compiler.content).to include('"discourse/initializers/my-initializer":')
      expect(compiler.content).to include("my-initializer")
    end

    it "applies theme AST transforms to inline templates" do
      compiler = ThemeJavascriptCompiler.new(12_345_678_910, "my theme name", minify: false)
      compiler.append_tree({ "discourse/components/mycomponent.js" => <<~JS })
        import { hbs } from "ember-cli-htmlbars";
        export default hbs`{{theme-i18n "my_translation_key"}}`;
      JS

      template_compiled_line = compiler.content.lines.find { |l| l.include?('"block":') }
      expect(template_compiled_line).to include("12345678910")
    end

    it "warns about files with unsupported extensions instead of compiling them" do
      compiler.append_tree(
        {
          "discourse/connectors/outlet/legacy.hbs" => "{{var}}",
          "discourse/initializers/legacy.js.es6" => "export default {};",
        },
      )
      expect(compiler.content).to include(
        "Unsupported file type: discourse/connectors/outlet/legacy.hbs",
        "Unsupported file type: discourse/initializers/legacy.js.es6",
      )
      expect(compiler.content).not_to include('"discourse/connectors/outlet/legacy":')
      expect(compiler.content).not_to include('"discourse/initializers/legacy":')
    end
  end

  describe "terser compilation" do
    let(:compiler) { ThemeJavascriptCompiler.new(1, "marks", minify: true) }

    it "applies terser and provides sourcemaps" do
      sources = {
        "multiply.js" =>
          "export const multiply = (firstValue, secondValue) => firstValue * secondValue;",
        "add.js" => "export const add = (firstValue, secondValue) => firstValue + secondValue;",
      }

      compiler.append_tree(sources)

      expect(compiler.content).to include("multiply")
      expect(compiler.content).to include("add")
      expect(compiler.content).not_to include("firstValue")
      expect(compiler.content).not_to include("secondValue")

      map = JSON.parse(compiler.source_map)
      expect(map["sources"]).to include("theme-1/multiply.js", "theme-1/add.js")
      expect(map["sourcesContent"].to_s).to include("const multiply")
      expect(map["sourcesContent"].to_s).to include("const add")
      expect(map["sourcesContent"].to_s).to include("firstValue")
      expect(map["sourcesContent"].to_s).to include("secondValue")
    end

    it "handles invalid JS" do
      compiler.append_tree({ "filename.js" => "if(someCondition" })
      expect(compiler.error).to be_a(ThemeJavascriptCompiler::CompileError)
      expect(compiler.error.message).to include(
        "[THEME 1 'marks'] Compile error:",
        "Unexpected token",
      )
      expect(compiler.content).to include('throw new Error("[THEME 1')
      expect(compiler.content).to include("Unexpected token")
    end
  end

  describe "ember-this-fallback" do
    it "applies its transforms" do
      compiler.append_tree({ "discourse/components/my-component.js" => <<~JS })
        import Component from "@glimmer/component";
        import { setComponentTemplate } from "@ember/component";
        import { hbs } from "ember-cli-htmlbars";
        export default class MyComponent extends Component {
          value = "foo";
        }
        setComponentTemplate(hbs`{{value}}`, MyComponent);
      JS

      expect(compiler.content).to include("ember-this-fallback")
      expect(compiler.content).to include("The `value` property path was used in the")
    end
  end

  describe "ember-template-imports" do
    it "applies its transforms" do
      compiler.append_tree({ "discourse/components/my-component.gjs" => <<~JS })
        import Component from "@glimmer/component";

        export default class MyComponent extends Component {
          <template>
            {{this.value}}
          </template>

          value = "foo";
        }
      JS

      expect(compiler.content).to include("\"discourse/components/my-component\":")
      expect(compiler.content).to include('value = "foo";')
      expect(compiler.content).to include("setComponentTemplate")
      expect(compiler.content).to include("createTemplateFactory")
    end
  end

  describe "customization source" do
    it "routes api entry points through a wrapper carrying the theme" do
      compiler.append_tree({ "initializers/direct.js" => <<~JS })
            import { withPluginApi } from "discourse/lib/plugin-api";
            export function direct() {
              withPluginApi((api) => api.source);
            }
          JS

      expect(compiler.content).to include("[_INTERNAL_SOURCE_KEY]: SOURCE")
      expect(compiler.content).to include('"type": "theme"')
      expect(compiler.content).to include('"id": 1')
    end

    it "attributes a namespace import too" do
      compiler.append_tree({ "initializers/indirect.js" => <<~JS })
            import * as pluginApi from "discourse/lib/plugin-api";
            const stored = pluginApi.withPluginApi;
            export function indirect() {
              stored((api) => api.source);
            }
          JS

      expect(compiler.content).to include("[_INTERNAL_SOURCE_KEY]: SOURCE")
    end
  end
end
