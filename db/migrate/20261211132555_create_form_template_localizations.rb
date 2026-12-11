# frozen_string_literal: true

class CreateFormTemplateLocalizations < ActiveRecord::Migration[8.0]
  def change
    add_column :form_templates, :locale, :string, limit: 20

    create_table :form_template_localizations do |t|
      t.bigint :form_template_id, null: false
      t.string :locale, limit: 20, null: false
      t.jsonb :entries, default: {}, null: false
      t.timestamps

      t.index %i[form_template_id locale], unique: true
    end
  end
end
