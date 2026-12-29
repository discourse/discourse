# frozen_string_literal: true

# Stores the source text next to each translated text, so the editor can find
# translations whose source text changed later.
class RestructureFormTemplateLocalizations < ActiveRecord::Migration[8.0]
  ATTRIBUTES = %w[label description placeholder none_label]

  def up
    rows = DB.query(<<~SQL)
      SELECT l.id, l.translations, t.template
      FROM form_template_localizations l
      JOIN form_templates t ON t.id = l.form_template_id
    SQL

    rows.each do |row|
      old = row.translations
      old = JSON.parse(old) if old.is_a?(String)
      next if !old.is_a?(Hash) || restructured?(old)

      fields =
        begin
          YAML.safe_load(row.template)
        rescue Psych::Exception
          next
        end
      next if !fields.is_a?(Array)

      restructured = restructure(old, fields)
      if restructured.empty?
        DB.exec("DELETE FROM form_template_localizations WHERE id = :id", id: row.id)
      else
        DB.exec(
          "UPDATE form_template_localizations SET translations = :translations::jsonb WHERE id = :id",
          id: row.id,
          translations: { "fields" => restructured }.to_json,
        )
      end
    end
  end

  def down
    raise ActiveRecord::IrreversibleMigration
  end

  private

  # Old translations hold strings where the new ones hold { text, source } objects.
  def restructured?(translations)
    name = translations["name"]
    fields = translations["fields"]
    (translations.keys - %w[name fields]).empty? &&
      (name.nil? || (name.is_a?(Hash) && name.key?("text"))) &&
      (
        fields.nil? ||
          (
            fields.is_a?(Hash) &&
              fields.values.all? { |copy| copy.is_a?(Hash) && copy.values.all?(Hash) }
          )
      )
  end

  def restructure(old, fields)
    old.each_with_object({}) do |(id, copy), result|
      field = fields.find { |f| f.is_a?(Hash) && f["id"].to_s == id }
      next if !field || !copy.is_a?(Hash)

      attributes = field["attributes"].is_a?(Hash) ? field["attributes"] : {}
      entries = {}
      ATTRIBUTES.each do |attribute|
        text = copy[attribute]
        source = attributes[attribute]
        if text.is_a?(String) && source.is_a?(String) && text.present? && source.present?
          entries[attribute] = { "text" => text, "source" => source }
        end
      end

      if copy["choices"].is_a?(Hash)
        choices =
          copy["choices"].each_with_object({}) do |(choice, text), choices|
            choices[choice] = { "text" => text, "source" => choice } if text.is_a?(String) &&
              text.present?
          end
        entries["choices"] = choices if choices.present?
      end

      result[id] = entries if entries.present?
    end
  end
end
