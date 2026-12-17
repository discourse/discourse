# frozen_string_literal: true

module Boards
  module Workflows
    module Schema
      MOVE_CARD_TO_COLUMN_OUTPUT_SCHEMA =
        DiscourseWorkflows::Schema.document(
          "board_id" => {
            "type" => "integer",
          },
          "column_id" => {
            "type" => "integer",
          },
          "card_id" => {
            "type" => "integer",
          },
          "topic_id" => {
            "type" => %w[integer null],
          },
          "changed" => {
            "type" => "boolean",
          },
          "topic" => {
            "type" => %w[object null],
            "properties" => DiscourseWorkflows::Schema::TOPIC_PROPERTIES,
          },
        )

      CREATE_BOARD_COLUMN_OUTPUT_SCHEMA = {
        "$schema" => DiscourseWorkflows::Schema::DRAFT_URI,
        "type" => "object",
        "properties" => {
          "column_id" => {
            "type" => "integer",
          },
          "title" => {
            "type" => "string",
          },
          "unicode_title" => {
            "type" => "string",
          },
        },
        "required" => %w[column_id title unicode_title],
        "additionalProperties" => false,
      }.freeze

      CREATE_BOARD_OUTPUT_SCHEMA = {
        "$schema" => DiscourseWorkflows::Schema::DRAFT_URI,
        "type" => "object",
        "properties" => {
          "board_id" => {
            "type" => "integer",
          },
          "slug" => {
            "type" => "string",
          },
          "name" => {
            "type" => "string",
          },
          "unicode_name" => {
            "type" => "string",
          },
        },
        "required" => %w[board_id slug name unicode_name],
        "additionalProperties" => false,
      }.freeze
    end
  end
end
