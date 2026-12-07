# frozen_string_literal: true

class CreateEventPostGenerations < ActiveRecord::Migration[8.1]
  def up
    create_table :discourse_event_post_generations, primary_key: [:post_id] do |t|
      t.integer :post_id, null: false
      t.bigint :generation, null: false
      t.foreign_key :posts, column: :post_id, on_delete: :cascade
    end

    # Keep the generation change atomic with deletion, including deletes by older app processes.
    execute <<~SQL
      CREATE FUNCTION discourse_event_advance_post_generation() RETURNS trigger
      LANGUAGE plpgsql AS $$
      BEGIN
        DELETE FROM discourse_post_event_invitees WHERE post_id = OLD.id;
        INSERT INTO discourse_event_post_generations (post_id, generation)
        SELECT id, 1 FROM posts WHERE id = OLD.id
        ON CONFLICT (post_id) DO UPDATE
        SET generation = discourse_event_post_generations.generation + 1;
        RETURN NULL;
      END;
      $$;

      CREATE TRIGGER discourse_event_advance_post_generation
      AFTER DELETE ON discourse_post_event_events
      FOR EACH ROW EXECUTE FUNCTION discourse_event_advance_post_generation();
    SQL
  end

  def down
    execute "DROP TRIGGER discourse_event_advance_post_generation ON discourse_post_event_events"
    execute "DROP FUNCTION discourse_event_advance_post_generation()"
    drop_table :discourse_event_post_generations
  end
end
