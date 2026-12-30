# frozen_string_literal: true

class AddFormTemplateLocalizations < ActiveRecord::Migration[8.0]
  def change
    add_column :form_templates, :locale, :string, limit: 20

    create_table :form_template_localizations do |t|
      t.references :form_template, null: false, index: false
      t.string :locale, limit: 20, null: false
      t.jsonb :translations, null: false

      t.timestamps null: false
    end

    add_index :form_template_localizations, %i[form_template_id locale], unique: true
  end
end
