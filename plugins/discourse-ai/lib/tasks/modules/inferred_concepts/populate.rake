# frozen_string_literal: true

if Discourse.allow_dev_populate?
  desc "Generates inferred concepts sample data (concepts, topics, views, sentiment)"
  task "ai:concepts:populate", %i[topics days seed] => [:environment] do |_, args|
    DiscourseAi::DiscourseDev::InferredConcepts.new(
      topics: args[:topics] || 300,
      days: args[:days] || 120,
      seed: args[:seed] || 42,
    ).populate!
  end

  desc "Removes the sample data created by ai:concepts:populate"
  task "ai:concepts:depopulate" => [:environment] do
    DiscourseAi::DiscourseDev::InferredConcepts.depopulate!
  end
end
