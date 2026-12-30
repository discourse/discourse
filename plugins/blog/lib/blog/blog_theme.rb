# frozen_string_literal: true

module ::Blog
  # Themes are documents in the plugin store. Editors change drafts
  # ("theme:<id>"); readers only ever see a frozen copy ("snapshot:<id>"), and
  # each blog keeps the one it shows on its row.
  class BlogTheme
    STORE = "discourse-blog-themes"
    MAX_THEMES = 30
    MAX_SNAPSHOTS = 20
    MAX_NAME_LENGTH = 100
    MAX_DESCRIPTION_LENGTH = 200
    MAX_CODE_BYTES = 65_536
    COLOR_FIELDS = %w[accent_color paper_color ink_color].freeze
    CODE_FIELDS = %w[css javascript].freeze
    TEMPLATE_FIELDS = TemplateRenderer::PAGES.map { |page| "template_#{page}" }.freeze
    MANIFEST_FIELDS = (%w[name description] + COLOR_FIELDS).freeze
    FIELDS = (MANIFEST_FIELDS + CODE_FIELDS + TEMPLATE_FIELDS).freeze

    BUILT_IN_PALETTE = {
      "accent_color" => "d64b2a",
      "paper_color" => "f5f0e6",
      "ink_color" => "19382d",
    }.freeze

    def self.defaults
      {
        "name" => I18n.t("blog.themes.default"),
        **BUILT_IN_PALETTE,
        "css" => "",
        "javascript" => "",
      }.merge(TEMPLATE_FIELDS.to_h { |field| [field, ""] })
    end

    def self.all
      drafts.order(:id).map { |row| PluginStore.cast_value(row.type_name, row.value) }
    end

    def self.count
      drafts.count
    end

    def self.find_by(id:)
      PluginStore.get(STORE, draft_key(id))
    end

    def self.find(id)
      find_by(id:) || raise(Discourse::NotFound)
    end

    # A draft's files, by path, for a copy or an unsaved preview of it.
    def self.assets_of(id)
      (id.presence && find_by(id:))&.dig("assets") || {}
    end

    # The row lock serialises concurrent changes to one draft until the
    # surrounding transaction ends.
    def self.find_and_lock(id)
      row = drafts.lock.find_by(key: draft_key(id))
      PluginStore.cast_value(row.type_name, row.value) if row
    end

    # Readers see the built-in preset until a theme is activated. An active
    # preset is stored by id only and resolved from the shipped files.
    def self.active_for(blog)
      stored = blog.active_theme
      return stored if stored && !stored["preset"]
      (stored && ThemePresets.find(stored["id"])) || ThemePresets.default
    end

    def self.active_anywhere?(theme)
      Instance.cached.any? { |blog| active_for(blog)["id"] == theme["id"] }
    end

    def self.snapshot(id)
      PluginStore.get(STORE, "snapshot:#{id}") || raise(Discourse::NotFound)
    end

    def self.create(values, source:, assets: nil)
      store(
        values.merge(
          "id" => SecureRandom.uuid,
          "revision" => 1,
          "source" => source,
          "locally_modified" => false,
          "assets" => assets || {},
        ),
      )
    end

    # A pull brings a new source and its files; a manual edit keeps the old ones
    # and marks the draft as diverged from its source.
    def self.revise(theme, values, source:, assets: nil)
      store(
        values.merge(
          "id" => theme["id"],
          "revision" => theme["revision"] + 1,
          "source" => source || theme["source"],
          "locally_modified" => source.nil? && theme["source"].present?,
          "assets" => assets || theme["assets"] || {},
        ),
      )
    end

    def self.destroy(theme)
      rows = PluginStoreRow.where(plugin_name: STORE, key: draft_key(theme["id"]))
      ThemeAssets.dereference(rows.pluck(:id))
      rows.destroy_all
    end

    # Readers use a copy, never the mutable draft or its Git source.
    def self.activate(theme, blog)
      active = theme["preset"] ? theme.slice("id", "preset") : snapshot_of(theme)
      record = Instance.find(blog.id)
      record.active_theme = active
      record.save!(validate: false)
      theme["preset"] ? theme : active
    end

    # A blog keeps showing its snapshot however many newer ones other blogs make.
    def self.prune_snapshots
      in_use = Instance.pluck(:active_theme).filter_map { |active| active&.dig("snapshot") }
      oldest =
        PluginStoreRow
          .where(plugin_name: STORE)
          .where("key LIKE 'snapshot:%'")
          .order(id: :desc)
          .offset(MAX_SNAPSHOTS)
      unused =
        PluginStoreRow
          .where(id: oldest.select(:id))
          .where.not(key: in_use.map { |id| "snapshot:#{id}" })
      ThemeAssets.dereference(unused.pluck(:id))
      unused.destroy_all
    end

    def self.snapshot_of(theme)
      snapshot = theme.merge("snapshot" => SecureRandom.uuid)
      save("snapshot:#{snapshot["snapshot"]}", snapshot)
    end
    private_class_method :snapshot_of

    def self.drafts
      PluginStoreRow.where(plugin_name: STORE).where("key LIKE 'theme:%'")
    end
    private_class_method :drafts

    def self.draft_key(id)
      "theme:#{id}"
    end
    private_class_method :draft_key

    def self.store(theme)
      save(draft_key(theme["id"]), theme)
    end
    private_class_method :store

    def self.save(key, theme)
      PluginStore.set(STORE, key, theme)
      ThemeAssets.reference(PluginStoreRow.where(plugin_name: STORE, key:).pick(:id), theme)
      theme
    end
    private_class_method :save
  end
end
