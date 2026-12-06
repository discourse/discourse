# frozen_string_literal: true

require_relative "../../../../script/bulk_import/discourse_merger/reaction_likes"

RSpec.describe BulkImport::DiscourseMerge::ReactionLikes do
  it "uses the full active-like scope against PostgreSQL" do
    options =
      ActiveRecord::Base
        .connection
        .raw_connection
        .conninfo_hash
        .slice(:host, :hostaddr, :port, :dbname, :user, :password, :sslmode)
        .reject { |_, value| value.to_s.empty? }
    PG.connect(options) do |connection|
      connection.transaction do
        connection.exec(<<~SQL)
          CREATE TEMP TABLE discourse_reactions_reactions (
            id bigint, reaction_type integer, reaction_value text, reaction_users_count integer, post_id bigint
          ) ON COMMIT DROP;
          CREATE TEMP TABLE discourse_reactions_reaction_users (
            id bigint, reaction_id bigint, post_id bigint, user_id bigint
          ) ON COMMIT DROP;
          CREATE TEMP TABLE posts (id bigint, topic_id bigint, deleted_at timestamp) ON COMMIT DROP;
          CREATE TEMP TABLE topics (id bigint, deleted_at timestamp) ON COMMIT DROP;
          CREATE TEMP TABLE users (id bigint) ON COMMIT DROP;
          CREATE TEMP TABLE post_actions (
            id bigint, user_id bigint, post_id bigint, post_action_type_id integer,
            deleted_at timestamp, disagreed_at timestamp, deferred_at timestamp, agreed_at timestamp
          ) ON COMMIT DROP;

          INSERT INTO discourse_reactions_reactions VALUES (34, 0, '+1', 1, 22), (35, 0, 'clap', 0, 22);
          INSERT INTO discourse_reactions_reaction_users VALUES (1, 34, 22, 100);
          INSERT INTO posts VALUES (22, 91, NULL);
          INSERT INTO topics VALUES (91, NULL);
          INSERT INTO users VALUES (100);
          INSERT INTO post_actions VALUES (99, 100, 22, 2, NULL, NULL, NULL, NULL);
        SQL

        expect(described_class.capture(connection)).to eq(
          "inactive" => 1,
          "likes" => [
            {
              "reaction_id" => 34,
              "membership_id" => 1,
              "topic_id" => 91,
              "post_id" => 22,
              "user_id" => 100,
              "like_id" => 99,
            },
          ],
        )

        %w[deleted_at disagreed_at deferred_at agreed_at].each do |column|
          connection.exec("UPDATE post_actions SET #{column} = now()")
          expect(described_class.capture(connection)).to be_nil
          connection.exec("UPDATE post_actions SET #{column} = NULL")
        end
      end
    end
  end
end
