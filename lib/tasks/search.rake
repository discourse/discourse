# frozen_string_literal: true

task "search:reindex" => :environment do
  ENV["RAILS_DB"] ? reindex_search : reindex_search_all_sites
end

def reindex_search(db = RailsMultisite::ConnectionManagement.current_db)
  puts "Reindexing '#{db}'"
  puts ""

  # Must run before posts, indexing a category queues all its posts for a reindex
  puts "Categories"
  reindex_search_records(Category)

  puts "Posts"
  reindex_search_records(Post) { |post| post.post_number == 1 ? post.topic : post }

  puts "Users"
  reindex_search_records(User)

  puts "Tags"
  reindex_search_records(Tag)
end

def reindex_search_records(model_class)
  model_class.in_batches do |batch|
    # Load records one at a time, a record loaded in a batch can be edited before
    # we get to it and we would overwrite its search data with the old content
    batch
      .pluck(:id)
      .each do |id|
        record = model_class.find_by(id: id)
        next if !record

        record = yield(record) if block_given?
        SearchIndexer.index(record, force: true)
        putc "."
      end
  end

  puts
end

def reindex_search_all_sites
  RailsMultisite::ConnectionManagement.each_connection { |db| reindex_search(db) }
end
