# frozen_string_literal: true

RSpec.describe Admin::ColorSchemesController do
  fab!(:admin)
  fab!(:moderator)
  fab!(:user)
  fab!(:theme)

  let(:valid_params) do
    {
      color_scheme: {
        name: "Such Design",
        colors: [{ name: "primary", hex: "FFBB00" }, { name: "secondary", hex: "888888" }],
      },
    }
  end

  describe "#index" do
    context "when logged in as an admin" do
      before { sign_in(admin) }

      it "returns JSON" do
        scheme_name = Fabricate(:color_scheme).name
        get "/admin/color_schemes.json"

        expect(response.status).to eq(200)
        scheme_names = response.parsed_body.map { |scheme| scheme["name"] }
        scheme_colors = response.parsed_body[0]["colors"]
        base_scheme_colors = ColorScheme.base.colors

        expect(scheme_names).to include(scheme_name)
        expect(scheme_colors[0]["name"]).to eq(base_scheme_colors[0].name)
        expect(scheme_colors[0]["hex"]).to eq(base_scheme_colors[0].hex)
      end

      it "serializes default colors even when not present in database" do
        scheme = ColorScheme.create_from_base({ name: "my color scheme" })
        scheme.colors.find_by(name: "primary").destroy!
        scheme_name = scheme.name

        get "/admin/color_schemes.json"
        expect(response.status).to eq(200)

        serialized_scheme = response.parsed_body.find { |s| s["name"] == "my color scheme" }
        scheme_colors = serialized_scheme["colors"]
        expect(scheme_colors[0]["name"]).to eq("primary")
        expect(scheme_colors[0]["hex"]).to eq(scheme.resolved_colors["primary"])
      end
    end

    shared_examples "color schemes inaccessible" do
      # parity: color-palettes.access.admin-only
      it "denies access with a 404 response" do
        get "/admin/color_schemes.json"

        expect(response.status).to eq(404)
        expect(response.parsed_body["errors"]).to include(I18n.t("not_found"))
      end
    end

    context "when logged in as a moderator" do
      before { sign_in(moderator) }

      include_examples "color schemes inaccessible"
    end

    context "when logged in as a non-staff user" do
      before { sign_in(user) }

      include_examples "color schemes inaccessible"
    end
  end

  describe "#create" do
    context "when logged in as an admin" do
      before { sign_in(admin) }

      # parity: color-palettes.create
      it "returns JSON" do
        post "/admin/color_schemes.json", params: valid_params

        expect(response.status).to eq(200)
        expect(response.parsed_body["id"]).to be_present
      end

      # parity: color-palettes.create
      it "returns failure with invalid params" do
        params = valid_params
        params[:color_scheme][:colors][0][:hex] = "cool color please"

        post "/admin/color_schemes.json", params: valid_params

        expect(response.status).to eq(422)
        expect(response.parsed_body["errors"]).to be_present
      end

      it "respects plugin restrictions on palette creation" do
        plugin = Plugin::Instance.new
        modifier = proc { false }
        plugin.register_modifier(:user_guardian_can_create_color_scheme, &modifier)

        expect do post "/admin/color_schemes.json", params: valid_params end.not_to change {
          ColorScheme.count
        }
        expect(response.status).to eq(403)
      ensure
        if plugin
          DiscoursePluginRegistry.unregister_modifier(
            plugin,
            :user_guardian_can_create_color_scheme,
            &modifier
          )
        end
      end
    end

    shared_examples "color scheme creation not allowed" do
      # parity: color-palettes.access.admin-only
      it "prevents creation with a 404 response" do
        params = valid_params
        params[:color_scheme][:colors][0][:hex] = "cool color please"

        expect do post "/admin/color_schemes.json", params: valid_params end.not_to change {
          ColorScheme.count
        }

        expect(response.status).to eq(404)
        expect(response.parsed_body["errors"]).to include(I18n.t("not_found"))
      end
    end

    context "when logged in as a moderator" do
      before { sign_in(moderator) }

      include_examples "color scheme creation not allowed"
    end

    context "when logged in as a non-staff user" do
      before { sign_in(user) }

      include_examples "color scheme creation not allowed"
    end
  end

  describe "#update" do
    fab!(:existing, :color_scheme)

    context "when logged in as an admin" do
      before { sign_in(admin) }

      it "respects plugin restrictions on theme edits" do
        plugin = Plugin::Instance.new
        locked_theme = Fabricate(:theme)
        locked_theme.set_default!
        theme_palette = Fabricate(:color_scheme, theme: locked_theme)
        modifier = proc { |allowed, _guardian, theme| allowed && theme.id != locked_theme.id }
        plugin.register_modifier(:user_guardian_can_edit_theme, &modifier)

        put "/admin/color_schemes/#{existing.id}.json",
            params: {
              color_scheme: {
                default_light_on_theme: true,
              },
            }
        expect(response.status).to eq(403)
        expect(locked_theme.reload.color_scheme_id).not_to eq(existing.id)

        put "/admin/color_schemes/#{theme_palette.id}.json",
            params: {
              color_scheme: {
                colors: valid_params[:color_scheme][:colors],
              },
            }
        expect(response.status).to eq(403)

        put "/admin/color_schemes/#{existing.id}.json", params: valid_params
        expect(response.status).to eq(200)
      ensure
        if plugin
          DiscoursePluginRegistry.unregister_modifier(
            plugin,
            :user_guardian_can_edit_theme,
            &modifier
          )
        end
      end

      # parity: color-palettes.edit
      it "returns success" do
        put "/admin/color_schemes/#{existing.id}.json", params: valid_params
        expect(response.status).to eq(200)

        existing.reload
        new_colors = valid_params[:color_scheme][:colors]
        updated_colors = existing.colors.map { |color| { name: color.name, hex: color.hex } }

        expect(new_colors & updated_colors).to eq(new_colors)
        expect(existing.name).to eq(valid_params[:color_scheme][:name])
      end

      # parity: color-palettes.edit
      it "returns failure with invalid params" do
        color_scheme = Fabricate(:color_scheme)
        params = valid_params

        params[:color_scheme][:colors][0][:name] = color_scheme.colors.first.name
        params[:color_scheme][:colors][0][:hex] = "cool color please"

        put "/admin/color_schemes/#{color_scheme.id}.json", params: params

        expect(response.status).to eq(422)
        expect(response.parsed_body["errors"]).to be_present
      end

      it "can set a light and dark color scheme as default on the theme" do
        Theme.find_default.update!(color_scheme_id: nil, dark_color_scheme_id: nil)
        params = valid_params

        params[:color_scheme][:default_light_on_theme] = true
        params[:color_scheme][:default_dark_on_theme] = true

        put "/admin/color_schemes/#{existing.id}.json", params: params

        default_theme = Theme.find_default
        expect(default_theme.color_scheme_id).to eq(existing.id)
        expect(default_theme.dark_color_scheme_id).to eq(existing.id)
      end

      it "can unset a light and dark color scheme as default on the theme" do
        Theme.find_default.update!(color_scheme_id: existing.id, dark_color_scheme_id: existing.id)
        params = valid_params

        params[:color_scheme][:default_light_on_theme] = false
        params[:color_scheme][:default_dark_on_theme] = false

        put "/admin/color_schemes/#{existing.id}.json", params: params

        default_theme = Theme.find_default
        expect(default_theme.color_scheme_id).to be_nil
        expect(default_theme.dark_color_scheme_id).to be_nil
      end

      it "does not change color schame default when params are not present" do
        Theme.find_default.update!(color_scheme_id: existing.id, dark_color_scheme_id: existing.id)

        put "/admin/color_schemes/#{existing.id}.json", params: valid_params

        default_theme = Theme.find_default
        expect(default_theme.color_scheme_id).to eq(existing.id)
        expect(default_theme.dark_color_scheme_id).to eq(existing.id)
      end

      # parity: color-palettes.edit.theme-owned
      it "creates a copy of the scheme with the original colors when editing colors of a theme-owned scheme" do
        existing.update!(theme_id: theme.id, base_scheme_id: nil)
        existing.colors.destroy_all
        existing.colors = [{ name: "primary", hex: "CCBB11" }, { name: "secondary", hex: "9900AA" }]
        existing.save!

        expect do
          put "/admin/color_schemes/#{existing.id}.json",
              params: {
                color_scheme: {
                  colors: [{ name: "primary", hex: "7711EE" }],
                },
              }
        end.to change { ColorScheme.unscoped.where(remote_copy: true).count }.by(1)
        expect(response.status).to eq(200)
        expect(response.parsed_body["colors"].find { |c| c["name"] == "primary" }["hex"]).to eq(
          "7711EE",
        )
        expect(
          response.parsed_body["colors"].find { |c| c["name"] == "primary" }["default_hex"],
        ).to eq("CCBB11")

        expect(existing.reload.base_scheme_id).to be_present

        base_scheme = ColorScheme.unscoped.find_by(id: existing.base_scheme_id)
        expect(base_scheme.colors.find_by(name: "primary").hex).to eq("CCBB11")
        expect(base_scheme.colors.find_by(name: "secondary").hex).to eq("9900AA")

        expect(existing.colors.find_by(name: "primary").hex).to eq("7711EE")
        expect(existing.colors.find_by(name: "secondary").hex).to eq("9900AA")

        expect do
          put "/admin/color_schemes/#{existing.id}.json",
              params: {
                color_scheme: {
                  colors: [{ name: "primary", hex: "2200FF" }],
                },
              }
        end.not_to change { ColorScheme.unscoped.count }
        expect(response.status).to eq(200)
        expect(response.parsed_body["colors"].find { |c| c["name"] == "primary" }["hex"]).to eq(
          "2200FF",
        )
        expect(
          response.parsed_body["colors"].find { |c| c["name"] == "primary" }["default_hex"],
        ).to eq("CCBB11")

        expect(base_scheme.colors.find_by(name: "primary").hex).to eq("CCBB11")
        expect(base_scheme.colors.find_by(name: "secondary").hex).to eq("9900AA")

        expect(existing.colors.find_by(name: "primary").hex).to eq("2200FF")
        expect(existing.colors.find_by(name: "secondary").hex).to eq("9900AA")
      end

      it "doesn't create a copy of the scheme when editing the user-selectable status of a theme-owned scheme" do
        existing.update!(theme_id: theme.id, user_selectable: false, base_scheme_id: nil)

        expect do
          put "/admin/color_schemes/#{existing.id}.json",
              params: {
                color_scheme: {
                  user_selectable: true,
                },
              }
        end.not_to change { ColorScheme.unscoped.count }

        expect(response.status).to eq(200)
        expect(existing.reload.user_selectable).to eq(true)
      end

      # parity: color-palettes.edit.theme-owned
      it "doesn't allow editing the name or base scheme of a theme-owned scheme" do
        existing.update!(theme_id: theme.id, name: "original name", base_scheme_id: nil)
        put "/admin/color_schemes/#{existing.id}.json",
            params: {
              color_scheme: {
                name: "A new name",
              },
            }
        expect(response.status).to eq(403)

        put "/admin/color_schemes/#{existing.id}.json",
            params: {
              color_scheme: {
                base_scheme_id: Fabricate(:color_scheme).id,
              },
            }
        expect(response.status).to eq(403)

        expect(existing.reload.name).to eq("original name")
        expect(existing.base_scheme_id).to be_nil
      end

      it "allows making a theme-owned palette the default theme's palette" do
        existing.update!(theme_id: theme.id)

        expect do
          put "/admin/color_schemes/#{existing.id}.json",
              params: {
                color_scheme: {
                  default_light_on_theme: true,
                },
              }
        end.not_to change { ColorScheme.unscoped.count }

        expect(response.status).to eq(200)
        expect(Theme.find_default.reload.color_scheme_id).to eq(existing.id)
      end
    end

    shared_examples "color scheme update not allowed" do
      # parity: color-palettes.access.admin-only
      it "prevents update with a 404 response" do
        put "/admin/color_schemes/#{existing.id}.json", params: valid_params

        expect(response.status).to eq(404)
        expect(response.parsed_body["errors"]).to include(I18n.t("not_found"))
      end
    end

    context "when logged in as a moderator" do
      before { sign_in(moderator) }

      include_examples "color scheme update not allowed"
    end

    context "when logged in as a non-staff user" do
      before { sign_in(user) }

      include_examples "color scheme update not allowed"
    end
  end

  describe "#destroy" do
    fab!(:existing, :color_scheme)

    context "when logged in as an admin" do
      before { sign_in(admin) }

      # parity: color-palettes.delete
      it "returns success" do
        expect { delete "/admin/color_schemes/#{existing.id}.json" }.to change {
          ColorScheme.count
        }.by(-1)
        expect(response.status).to eq(200)
      end

      # parity: color-palettes.delete.theme-owned
      it "doesn't allow deleting a theme-owned palette" do
        existing.update!(theme_id: theme.id)

        expect { delete "/admin/color_schemes/#{existing.id}.json" }.not_to change {
          ColorScheme.count
        }
        expect(response.status).to eq(403)
      end
    end

    shared_examples "color scheme deletion not allowed" do
      # parity: color-palettes.access.admin-only
      it "prevents deletion with a 404 response" do
        delete "/admin/color_schemes/#{existing.id}.json"

        expect(response.status).to eq(404)
        expect(response.parsed_body["errors"]).to include(I18n.t("not_found"))
      end
    end

    context "when logged in as a moderator" do
      before { sign_in(moderator) }

      include_examples "color scheme deletion not allowed"
    end

    context "when logged in as a non-staff user" do
      before { sign_in(user) }

      include_examples "color scheme deletion not allowed"
    end
  end
end
