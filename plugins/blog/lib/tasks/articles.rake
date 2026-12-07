# frozen_string_literal: true

desc "Copy rebaked discussion posts' HTML into their published articles now, without waiting for the hourly job"
task "blog:refresh_articles" => :environment do
  refreshed = Blog::Publication.refresh_rebaked!
  puts "Refreshed #{refreshed} published #{"article".pluralize(refreshed)}."
end
