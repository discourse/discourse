# frozen_string_literal: true

class CreateVideoPlatformTables < ActiveRecord::Migration[8.0]
  def change
    create_table :video_providers do |t|
      t.string :name, limit: 100, null: false
      t.string :adapter, limit: 64, null: false
      t.integer :storage_mode, null: false, default: 0
      t.boolean :enabled, null: false, default: true
      t.boolean :is_default, null: false, default: false
      t.text :encrypted_credentials
      t.jsonb :config, null: false, default: {}
      t.integer :source_retention_policy, null: false, default: 0
      t.integer :source_retention_days
      t.boolean :backup_to_store, null: false, default: false
      t.timestamps
    end

    add_index :video_providers, :name, unique: true
    add_index :video_providers,
              :is_default,
              unique: true,
              where: "is_default = true",
              name: "idx_video_providers_unique_default"
    add_index :video_providers, :adapter

    create_table :video_assets do |t|
      t.string :token, limit: 32, null: false
      t.bigint :upload_id, null: false
      t.bigint :video_provider_id, null: false
      t.integer :state, null: false, default: 0
      t.integer :progress_percent, null: false, default: 0
      t.string :external_upload_id
      t.string :external_job_id
      t.string :external_asset_id
      t.string :external_playback_id
      t.string :storage_prefix
      t.string :manifest_path
      t.string :dash_manifest_path
      t.string :fallback_mp4_path
      t.string :storyboard_vtt_path
      t.bigint :poster_upload_id
      t.string :blurhash, limit: 64
      t.integer :duration_ms
      t.integer :width
      t.integer :height
      t.float :frame_rate
      t.boolean :has_audio, null: false, default: true
      t.string :source_codec, limit: 64
      t.string :hdr_format, limit: 32
      t.bigint :total_output_bytes
      t.jsonb :renditions, null: false, default: []
      t.string :error_code, limit: 100
      t.text :error_message
      t.integer :attempts, null: false, default: 0
      t.datetime :source_backed_up_at
      t.datetime :source_archived_at
      t.datetime :source_pruned_at
      t.datetime :started_at
      t.datetime :completed_at
      t.timestamps
    end

    add_index :video_assets, :token, unique: true
    add_index :video_assets, :upload_id, unique: true
    add_index :video_assets, :video_provider_id
    add_index :video_assets, :state
    add_index :video_assets, :poster_upload_id
    add_index :video_assets, :external_upload_id
    add_index :video_assets, :external_job_id
    add_index :video_assets, :external_asset_id
    add_index :video_assets, %i[state completed_at], name: "idx_video_assets_state_completed_at"

    create_table :video_tracks do |t|
      t.bigint :video_asset_id, null: false
      t.integer :kind, null: false, default: 0
      t.string :language, limit: 16, null: false
      t.string :label, limit: 100, null: false
      t.integer :source, null: false, default: 0
      t.string :path
      t.bigint :upload_id
      t.text :transcript_text
      t.timestamps
    end

    add_index :video_tracks, :video_asset_id
    add_index :video_tracks, :upload_id
    add_index :video_tracks,
              %i[video_asset_id kind language],
              unique: true,
              name: "idx_video_tracks_unique_lang"

    create_table :video_usage_events do |t|
      t.bigint :video_provider_id, null: false
      t.bigint :video_asset_id
      t.integer :user_id
      t.integer :event_type, null: false, default: 0
      t.integer :duration_seconds, null: false, default: 0
      t.bigint :output_bytes, null: false, default: 0
      t.datetime :created_at, null: false
    end

    add_index :video_usage_events, :video_provider_id
    add_index :video_usage_events, :video_asset_id
    add_index :video_usage_events, %i[video_provider_id created_at]

    create_table :video_credit_allocations do |t|
      t.bigint :video_provider_id, null: false
      t.integer :monthly_encoded_minutes, null: false, default: 0
      t.integer :monthly_used_seconds, null: false, default: 0
      t.integer :soft_limit_percentage, null: false, default: 80
      t.datetime :last_reset_at
      t.timestamps
    end

    add_index :video_credit_allocations, :video_provider_id, unique: true
  end
end
