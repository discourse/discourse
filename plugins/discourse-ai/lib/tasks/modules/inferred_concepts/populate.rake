# frozen_string_literal: true

desc "Creates sample inferred concepts data (topics, concepts, views, sentiment) for development"
task "ai:concepts:populate", %i[topics days seed] => [:environment] do |_, args|
  DiscourseAi::InferredConcepts::SampleData.new(
    topics: args[:topics] || 240,
    days: args[:days] || 120,
    seed: args[:seed] || 42,
  ).populate!
end

desc "Removes sample inferred concepts data created by ai:concepts:populate"
task "ai:concepts:depopulate" => [:environment] do
  DiscourseAi::InferredConcepts::SampleData.depopulate!
end
