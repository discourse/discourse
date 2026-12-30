# frozen_string_literal: true

class MigrateSolvedCategoryCustomFieldsToCategorySettings < ActiveRecord::Migration[8.1]
  # 20 years in hours (matches DiscourseSolved::MAX_AUTO_CLOSE_HOURS without referencing app code).
  MAX_AUTO_CLOSE_HOURS = 175_316

  def up
    # Preserves each field's live user-facing effective value when duplicate
    # (category_id, name) rows exist in category_custom_fields:
    # - enable_accepted_answers: ANY 'true' row enables solutions, matching
    #   AcceptedAnswerCache, Support.find_matches, and status:unsolved queries.
    # - notify_on_staff_accept_solved & empty_box_on_unsolved: exact single 'true'
    #   row, matching Category#*_? where duplicates deserialize as an Array (!= "true").
    # - shared_issues_enabled: defaults to true; false only for a single 'false' row,
    #   matching Category#shared_issues_enabled? (!= "false").
    # - auto_close_hours: latest row by id, non-negative integer capped at MAX_AUTO_CLOSE_HOURS.
    # Old processes still read these rows until they stop; the post-deploy
    # migrations reconcile late writes and then delete them.
    execute <<~SQL
      INSERT INTO discourse_solved_category_settings (
        category_id,
        enable_accepted_answers,
        notify_on_staff_accept_solved,
        empty_box_on_unsolved,
        shared_issues_enabled,
        auto_close_hours,
        created_at,
        updated_at
      )
      SELECT
        ccf.category_id,
        COALESCE(
          BOOL_OR(ccf.value = 'true') FILTER (WHERE ccf.name = 'enable_accepted_answers'),
          FALSE
        ) AS enable_accepted_answers,
        (
          COUNT(*) FILTER (WHERE ccf.name = 'notify_on_staff_accept_solved') = 1
          AND COALESCE(
            BOOL_OR(ccf.value = 'true') FILTER (WHERE ccf.name = 'notify_on_staff_accept_solved'),
            FALSE
          )
        ) AS notify_on_staff_accept_solved,
        (
          COUNT(*) FILTER (WHERE ccf.name = 'empty_box_on_unsolved') = 1
          AND COALESCE(
            BOOL_OR(ccf.value = 'true') FILTER (WHERE ccf.name = 'empty_box_on_unsolved'),
            FALSE
          )
        ) AS empty_box_on_unsolved,
        NOT (
          COUNT(*) FILTER (WHERE ccf.name = 'enable_shared_issues') = 1
          AND COALESCE(
            BOOL_OR(ccf.value = 'false') FILTER (WHERE ccf.name = 'enable_shared_issues'),
            FALSE
          )
        ) AS shared_issues_enabled,
        COALESCE(
          (
            ARRAY_AGG(
              CASE
                WHEN ccf.value ~ '^\\s*\\+?\\d+' THEN
                  CASE
                    WHEN LENGTH(SUBSTRING(ccf.value FROM '^\\s*\\+?0*(\\d+)')) > 6 THEN #{MAX_AUTO_CLOSE_HOURS}
                    ELSE LEAST(SUBSTRING(ccf.value FROM '^\\s*\\+?0*(\\d+)')::integer, #{MAX_AUTO_CLOSE_HOURS})
                  END
                ELSE 0
              END
              ORDER BY ccf.id DESC
            ) FILTER (WHERE ccf.name = 'solved_topics_auto_close_hours')
          )[1],
          0
        ) AS auto_close_hours,
        NOW(),
        NOW()
      FROM category_custom_fields ccf
      INNER JOIN categories c ON c.id = ccf.category_id
      WHERE ccf.name IN (
        'enable_accepted_answers',
        'notify_on_staff_accept_solved',
        'empty_box_on_unsolved',
        'enable_shared_issues',
        'solved_topics_auto_close_hours'
      )
      GROUP BY ccf.category_id
      ON CONFLICT (category_id) DO NOTHING
    SQL
  end

  def down
    raise ActiveRecord::IrreversibleMigration
  end
end
