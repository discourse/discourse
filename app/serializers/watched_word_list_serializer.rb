# frozen_string_literal: true

class WatchedWordListSerializer < ApplicationSerializer
  attributes :actions, :words, :compiled_regular_expressions, :message_bus_last_id

  def actions
    if SiteSetting.tagging_enabled
      WatchedWord.actions.keys
    else
      WatchedWord.actions.keys.filter { |k| k != :tag }
    end
  end

  def words
    object.map { |word| WatchedWordSerializer.new(word, root: false) }
  end

  def compiled_regular_expressions
    expressions = {}
    actions.each do |action|
      expressions[action] = WordWatcher.serialized_regexps_for_action(action)
    end
    expressions
  end

  def message_bus_last_id
    MessageBus.last_id("/watched_words/upload")
  end
end
