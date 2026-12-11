# frozen_string_literal: true

module DiscourseAi
  module DiscourseDev
    # Generates inferred concepts sample data for development and PR sandboxes.
    #
    # Names come from Faker; the shape comes from a small probabilistic model
    # (MODEL). With enough topics the data shows what the concept activity
    # report needs: a hierarchy, a few dominant concepts (Zipf), rising and
    # falling concepts, a recent negative spike, concepts that co-occur and
    # sit near each other in embedding space, and groups that favour some
    # branches. Everything created is recorded so `depopulate!` can remove it.
    class InferredConcepts
      STORE_KEY = "inferred_concepts_sample_data"

      MODEL = {
        roots: 6,
        children: 2..5,
        zipf_exponent: 1.1, # concept popularity: weight = 1 / rank^s
        trend_sd: 0.8, # per concept; > 0 rises over the period, < 0 fades
        spike: {
          days: 10,
          boost: 5.0,
          bias: -0.8,
        }, # one concept bursts negatively
        sentiment_sd: 0.45, # concept bias around neutral
        post_noise_sd: 0.55, # per post, added to the concept bias
        related_per_concept: 0..2, # cross-branch concepts that co-occur and are neighbours
        related_tag_chance: 0.3,
        parent_tag_chance: 0.5,
        mean_replies: 3.0,
        views_per_post: 25,
        view_half_life_days: 4.0,
        logged_in_share: 0.5,
        like_chance: 0.12,
        group_affinity: 0.6, # chance a topic author comes from the branch's group
      }.freeze

      SENTIMENTS = %i[negative neutral positive].freeze

      def self.populated?
        PluginStore.get(DiscourseAi::PLUGIN_NAME, STORE_KEY).present?
      end

      def self.ensure_allowed!
        if Rails.env.production? && !Discourse.allow_dev_populate?
          raise 'To run this on a production site, set the `ALLOW_DEV_POPULATE` environment variable to "1"'
        end
      end

      def initialize(topics: 300, days: 120, users: 40, groups: 3, seed: 42, log: nil)
        @topic_count = topics.to_i
        @days = days.to_i
        @user_count = users.to_i
        @group_count = groups.to_i
        @random = Random.new(seed.to_i)
        @log = log || ->(msg) { puts msg }
        @now = Time.zone.now
        @record = { user_ids: [], group_ids: [], category_ids: [], concept_ids: [], topic_ids: [] }
        @faker = load_faker(seed.to_i)
      end

      def populate!
        self.class.ensure_allowed!
        if self.class.populated?
          raise "Sample data already present. Run ai:concepts:depopulate first."
        end

        RateLimiter.disable
        @sentiment_model =
          DiscourseAi::Sentiment::PostClassification.active_model_name_for(:sentiment)
        build_concepts
        build_people
        build_categories
        @topic_count.times { create_topic }
        write_embeddings
        PluginStore.set(DiscourseAi::PLUGIN_NAME, STORE_KEY, @record)
        @log.call(
          "Created #{@concepts.size} concepts, #{@topic_count} topics, #{@users.size} users and #{@groups.size} groups.",
        )
      ensure
        RateLimiter.enable
      end

      def self.depopulate!(log: ->(msg) { puts msg })
        ensure_allowed!
        record = PluginStore.get(DiscourseAi::PLUGIN_NAME, STORE_KEY)&.with_indifferent_access
        return log.call("No inferred concepts sample data found.") if record.blank?

        topic_ids = record[:topic_ids]
        post_ids = Post.with_deleted.where(topic_id: topic_ids).pluck(:id)
        ClassificationResult.where(target_type: "Post", target_id: post_ids).delete_all
        PostAction.where(post_id: post_ids).delete_all
        [InferredConceptTopic, TopicViewStat, TopicViewItem, PostTiming].each do |model|
          model.where(topic_id: topic_ids).delete_all
        end
        InferredConceptPost.where(post_id: post_ids).delete_all

        system_user = Discourse.system_user
        context = "ai:concepts:depopulate"
        Topic
          .with_deleted
          .where(id: topic_ids)
          .find_each do |topic|
            first_post = topic.posts.with_deleted.find_by(post_number: 1)
            next topic.destroy! if !first_post
            PostDestroyer.new(system_user, first_post, force_destroy: true, context:).destroy
          end

        InferredConcept.where(id: record[:concept_ids]).order(parent_id: :desc).destroy_all
        Group.where(id: record[:group_ids]).destroy_all
        User
          .where(id: record[:user_ids])
          .find_each do |user|
            # Their posts are gone; stale stats would block deleting backdated users.
            user.user_stat&.update_columns(first_post_created_at: nil, post_count: 0)
            UserDestroyer.new(system_user).destroy(user, delete_posts: true, context:)
          end
        Category
          .where(id: record[:category_ids])
          .find_each do |category|
            category.destroy! if !category.topics.where.not(id: category.topic_id).exists?
          end

        PluginStore.remove(DiscourseAi::PLUGIN_NAME, STORE_KEY)
        log.call("Removed #{topic_ids.size} topics and #{record[:concept_ids].size} concepts.")
      end

      private

      # --- the model -----------------------------------------------------------

      def build_concepts
        @concepts = []
        MODEL[:roots].times do
          root = add_concept(nil)
          @random.rand(MODEL[:children]).times { add_concept(root) }
        end
        @leaves = @concepts.select { |c| c[:parent] }

        @leaves
          .shuffle(random: @random)
          .each_with_index do |leaf, rank|
            leaf[:weight] = 1.0 / ((rank + 1)**MODEL[:zipf_exponent])
            leaf[:trend] = gaussian * MODEL[:trend_sd]
            leaf[:bias] = gaussian * MODEL[:sentiment_sd]
            leaf[:related] = []
          end
        @spike = @leaves.sample(random: @random)

        @leaves.each do |leaf|
          others = @leaves.reject { |o| o[:parent].equal?(leaf[:parent]) }
          others
            .sample(@random.rand(MODEL[:related_per_concept]), random: @random)
            .each do |other|
              leaf[:related] |= [other]
              other[:related] |= [leaf]
            end
        end
      end

      def add_concept(parent)
        name = unique_name { parent ? @faker&.call(:child) : @faker&.call(:root) }
        concept =
          InferredConcept.create!(
            name: name,
            description: "Sample concept#{parent ? " under #{parent[:record].name}" : ""}.",
            parent: parent&.dig(:record),
            status: :active,
          )
        @record[:concept_ids] << concept.id
        (@concepts << { record: concept, parent: parent }).last
      end

      def build_people
        @users =
          @user_count.times.map do |i|
            username = UserNameSuggester.suggest(@faker&.call(:username) || "sample_user_#{i}")
            user =
              User.create!(
                username: username,
                name: username.titleize,
                email: "#{username}@sample.invalid",
                active: true,
                approved: true,
                trust_level: @random.rand(1..3),
              )
            @record[:user_ids] << user.id
            user
          end

        roots = @concepts.reject { |c| c[:parent] }
        @groups =
          @group_count.times.map do |i|
            name = UserNameSuggester.suggest(@faker&.call(:group) || "sample_group_#{i}")
            group = Group.create!(name: name, visibility_level: Group.visibility_levels[:public])
            @record[:group_ids] << group.id
            members = @users.sample([@users.size / 3, 1].max, random: @random)
            members.each { |user| group.add(user) }
            { record: group, members: members, roots: roots.sample(2, random: @random) }
          end
      end

      def build_categories
        @categories =
          4.times.map do |i|
            name = unique_category_name(@faker&.call(:category) || "Sample category #{i + 1}")
            category = Category.create!(name: name, user: Discourse.system_user)
            @record[:category_ids] << category.id
            category
          end
        # Each branch leans towards one category.
        @concepts
          .reject { |c| c[:parent] }
          .each { |root| root[:category] = @categories.sample(random: @random) }
      end

      # --- generating content ----------------------------------------------------

      def create_topic
        created_at = @now - (@days * @random.rand**1.6).days - @random.rand(0..86_399).seconds
        leaf = pick_leaf(created_at)
        tags = topic_tags(leaf)
        category =
          @random.rand < 0.8 ? leaf[:parent][:category] : @categories.sample(random: @random)
        title =
          @faker&.call(:title, leaf[:record].name) ||
            "#{leaf[:record].name} question #{@record[:topic_ids].size + 1}"

        first =
          create_post(pick_author(leaf), leaf, created_at, title: title, category: category.id)
        topic = first.topic
        @record[:topic_ids] << topic.id
        tags.each do |concept, relevance, primary|
          InferredConceptTopic.create!(topic:, inferred_concept: concept, relevance:, primary:)
          InferredConceptPost.create!(post: first, inferred_concept: concept, relevance:, primary:)
        end

        replies = (-Math.log(1 - @random.rand) * MODEL[:mean_replies]).round
        replies += 8 if spiking?(leaf, created_at)
        last = created_at
        replies.times do
          last = [last + @random.rand(10..600).minutes, @now].min
          reply = create_post(@users.sample(random: @random), leaf, last, topic_id: topic.id)
          InferredConceptPost.create!(
            post: reply,
            inferred_concept: leaf[:record],
            relevance: @random.rand(0.5..0.9).round(2),
            primary: true,
          )
        end

        create_views(topic, leaf, created_at, replies + 1)
      end

      def pick_leaf(time)
        age = 1.0 - ((@now - time) / @days.days).clamp(0.0, 1.0) # 0 = oldest, 1 = now
        weights =
          @leaves.map do |leaf|
            weight = leaf[:weight] * Math.exp(leaf[:trend] * (age - 0.5))
            spiking?(leaf, time) ? weight * MODEL[:spike][:boost] : weight
          end
        pick_weighted(@leaves, weights)
      end

      def topic_tags(leaf)
        tags = [[leaf[:record], @random.rand(0.75..0.98).round(2), true]]
        if @random.rand < MODEL[:parent_tag_chance]
          tags << [leaf[:parent][:record], @random.rand(0.4..0.7).round(2), false]
        end
        leaf[:related].each do |other|
          next if @random.rand >= MODEL[:related_tag_chance]
          tags << [other[:record], @random.rand(0.35..0.75).round(2), false]
        end
        tags
      end

      def pick_author(leaf)
        group = @groups.find { |g| g[:roots].any? { |root| root.equal?(leaf[:parent]) } }
        pool = group && @random.rand < MODEL[:group_affinity] ? group[:members] : @users
        pool.sample(random: @random)
      end

      def create_post(user, leaf, time, **opts)
        sentiment = sentiment_for(leaf, time)
        raw = @faker&.call(:paragraph) || "Sample post about #{leaf[:record].name.downcase}."
        post =
          PostCreator.new(
            user,
            raw: raw,
            created_at: time,
            skip_validations: true,
            skip_jobs: true,
            **opts,
          ).create!
        dominant = @random.rand(0.62..0.95)
        others = SENTIMENTS - [sentiment]
        split = @random.rand * (1 - dominant)
        ClassificationResult.create!(
          target: post,
          model_used: @sentiment_model,
          classification_type: "sentiment",
          classification: {
            sentiment => dominant,
            others[0] => split,
            others[1] => 1 - dominant - split,
          },
        )
        post
      end

      def sentiment_for(leaf, time)
        bias = spiking?(leaf, time) ? MODEL[:spike][:bias] : leaf[:bias]
        score = bias + gaussian * MODEL[:post_noise_sd]
        score > 0.35 ? :positive : (score < -0.35 ? :negative : :neutral)
      end

      def spiking?(leaf, time)
        leaf.equal?(@spike) && (@now - time) < MODEL[:spike][:days].days
      end

      # Daily view stats decaying from creation, one topic_views row and some
      # post_timings per logged-in viewer, and some likes.
      def create_views(topic, leaf, created_at, post_count)
        total = (MODEL[:views_per_post] * post_count * Math.exp(gaussian * 0.6)).round
        days = (created_at.to_date..@now.to_date).to_a
        shares = days.each_index.map { |i| 0.5**(i / MODEL[:view_half_life_days]) + 0.02 }
        rows =
          days.each_with_index.filter_map do |day, i|
            views = (total * shares[i] / shares.sum).round
            next if views.zero?
            logged_in = (views * MODEL[:logged_in_share]).round
            {
              topic_id: topic.id,
              viewed_at: day,
              anonymous_views: views - logged_in,
              logged_in_views: logged_in,
            }
          end
        return if rows.empty?
        TopicViewStat.insert_all(rows)
        topic.update_columns(views: rows.sum { |r| r[:anonymous_views] + r[:logged_in_views] })

        viewers =
          (@users - [topic.user]).sample(
            [rows.sum { |r| r[:logged_in_views] } / 3, 1].max,
            random: @random,
          )
        posts = topic.posts.pluck(:post_number, :id, :created_at)
        TopicViewItem.insert_all(
          viewers.map do |u|
            {
              topic_id: topic.id,
              user_id: u.id,
              viewed_at: rows.sample(random: @random)[:viewed_at],
            }
          end,
        )
        timings = []
        likes = []
        viewers.each do |user|
          posts
            .first(@random.rand(1..posts.size))
            .each do |number, post_id, posted_at|
              timings << {
                topic_id: topic.id,
                post_number: number,
                user_id: user.id,
                msecs: @random.rand(2_000..30_000),
              }
              next if @random.rand >= MODEL[:like_chance]
              liked_at = [posted_at + @random.rand(5..2_000).minutes, @now].min
              likes << {
                post_id:,
                user_id: user.id,
                post_action_type_id: PostActionType::LIKE_POST_ACTION_ID,
                created_at: liked_at,
                updated_at: liked_at,
              }
            end
        end
        PostTiming.insert_all(timings) if timings.present?
        PostAction.insert_all(likes) if likes.present?
      end

      # Synthetic vectors: each branch has a direction, children add noise and
      # related concepts share an extra component, so "Neighbor concepts"
      # works without calling an embeddings provider.
      def write_embeddings
        return if !DiscourseAi::Embeddings.enabled?

        vector_def = EmbeddingDefinition.find(SiteSetting.ai_embeddings_selected_model)
        dims = vector_def.dimensions.to_i
        schema = DiscourseAi::Embeddings::Schema.for(InferredConcept, vector_def: vector_def)
        vector = -> { Array.new(dims) { gaussian } }
        shared = Hash.new { |hash, key| hash[key] = vector.call }

        @concepts.each { |c| c[:vector] = vector.call if !c[:parent] }
        @concepts.each do |concept|
          v = concept[:vector]
          if concept[:parent]
            v = concept[:parent][:vector].zip(vector.call).map { |a, b| 0.55 * a + 0.6 * b }
            concept[:related].each do |other|
              key = [concept, other].map { |c| c[:record].id }.sort
              v = v.zip(shared[key]).map { |a, b| a + 0.6 * b }
            end
          end
          norm = Math.sqrt(v.sum { |x| x * x })
          schema.store(concept[:record], v.map { |x| (x / norm).round(5) }, "sample-data")
        end
      end

      # --- helpers ---------------------------------------------------------------

      def load_faker(seed)
        require "faker"
        Faker::Config.random = Random.new(seed)
        lambda do |kind, *args|
          case kind
          when :root
            Faker::Commerce.department(max: 1)
          when :child
            "#{Faker::Hacker.adjective.capitalize} #{Faker::Hacker.noun}"
          when :username
            Faker::Internet.username(specifier: 4..12, separators: %w[_])
          when :group
            Faker::Hacker.noun.parameterize(separator: "_").first(15) + "_team"
          when :category
            Faker::Commerce.department(max: 1)
          when :title
            "#{args.first}: #{Faker::Hacker.say_something_smart}".first(120)
          when :paragraph
            Faker::Lorem.paragraph(sentence_count: @random.rand(1..4))
          end
        end
      rescue LoadError
        @log.call("Faker isn't installed; using generic names.")
        nil
      end

      def unique_name
        name = nil
        10.times do
          name = yield
          if name.present? && !InferredConcept.exists?(["lower(name) = ?", name.downcase])
            return name
          end
        end
        "Sample concept #{@concepts.size + 1}"
      end

      def unique_category_name(name)
        return name if !Category.exists?(name: name)
        "#{name} #{@record[:category_ids].size + 1}"
      end

      def pick_weighted(items, weights)
        target = @random.rand * weights.sum
        items.each_with_index do |item, i|
          target -= weights[i]
          return item if target <= 0
        end
        items.last
      end

      def gaussian
        Math.sqrt(-2 * Math.log(1 - @random.rand)) * Math.cos(2 * Math::PI * @random.rand)
      end
    end
  end
end
