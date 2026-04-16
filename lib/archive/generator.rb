# frozen_string_literal: true

require "fileutils"

module Archive
  class Generator
    def initialize(config)
      @config = config
      @output_path = config[:output_path]
      @base_url = (config[:base_url] || "").chomp("/")
      @topics_per_page = config[:topics_per_page] || 30
      @posts_per_page = config[:posts_per_page] || 20
      @avatars_mode = config[:avatars] || "letters"
    end

    def generate
      puts "Connecting to database..."
      @db = Database.new(@config[:database])

      puts "Loading site settings..."
      @site_settings = @db.site_settings

      puts "Loading categories..."
      @categories = @db.categories

      puts "Loading tags..."
      @tags = @db.tags

      puts "Loading users..."
      @users = @db.users
      @users_by_id = @users.each_with_object({}) { |u, h| h[u.id] = u }

      if @avatars_mode == "images"
        puts "Loading avatar images..."
        load_avatar_images
      end

      @renderer = Renderer.new(
        site_settings: @site_settings,
        categories: @categories,
        tags: @tags,
        base_url: @base_url,
      )

      @link_rewriter = LinkRewriter.new(
        base_url: @base_url,
        site_domain: @config[:site_domain],
      )

      puts "Preparing output directory..."
      prepare_output

      puts "Generating assets..."
      generate_assets

      puts "Generating homepage..."
      generate_homepage

      puts "Generating category pages..."
      generate_category_pages

      puts "Generating topic pages..."
      generate_topic_pages

      puts "Generating user pages..."
      generate_user_pages

      puts "Generating tag pages..."
      generate_tag_pages

      puts "Generating categories index..."
      generate_categories_index

      puts "Generating search page..."
      generate_search_page

      puts "Generating 404 page..."
      generate_404

      puts "\nArchive generated at: #{@output_path}"
      puts "Serve with: python3 -m http.server -d #{@output_path}"
    ensure
      @db&.close
    end

    private

    def prepare_output
      FileUtils.mkdir_p(@output_path)
    end

    def generate_assets
      color_scheme = @db.color_scheme
      pipeline = AssetPipeline.new(output_path: @output_path, color_scheme: color_scheme)
      pipeline.generate

      uploads_path = @config[:uploads_path]
      pipeline.copy_uploads(uploads_path) if uploads_path
    end

    def load_avatar_images
      user_ids = @users.select { |u| u.uploaded_avatar_id }.map(&:id)
      return if user_ids.empty?

      avatar_data = @db.avatar_uploads(user_ids)
      uploads_path = @config[:uploads_path]
      uploads_path = nil if uploads_path.nil? || uploads_path.empty?

      avatar_data.each do |user_id, info|
        user = @users_by_id[user_id]
        next unless user

        original_url = info[:url]
        next unless original_url

        if uploads_path
          # The upload URL is relative to the Discourse public/ dir
          # e.g., /uploads/default/original/1X/abc123.png
          # The uploads_path points to public/uploads/
          source_file = File.join(uploads_path, original_url.sub(%r{\A/uploads/}, ""))
          if File.exist?(source_file)
            dest = File.join(@output_path, original_url)
            FileUtils.mkdir_p(File.dirname(dest))
            FileUtils.cp(source_file, dest) unless File.exist?(dest)
            user.avatar_url = original_url
          end
        else
          # No uploads path — reference the URL directly
          # (works if uploads are on a CDN or the original site is still up)
          user.avatar_url = original_url
        end
      end

      assigned = @users.count { |u| u.avatar_url }
      puts "  #{assigned} avatar images assigned (#{user_ids.size - assigned} users use letter avatars)"
    end

    def generate_homepage
      generate_topic_list_pages(
        title: @site_settings.title,
        base_path: "",
        output_base: "",
        description: @site_settings.site_description,
      )
    end

    def generate_category_pages
      @categories.each do |category|
        puts "  Category: #{category.name}"

        generate_topic_list_pages(
          title: category.name,
          base_path: category.url,
          output_base: category.url,
          category_id: category.id,
          description: category.description,
          breadcrumbs: category_breadcrumbs(category),
        )
      end
    end

    def generate_topic_list_pages(title:, base_path:, output_base:, category_id: nil, tag_name: nil, description: nil, breadcrumbs: [])
      total = @db.topic_count(category_id: category_id, tag_name: tag_name)
      total_pages = [(total.to_f / @topics_per_page).ceil, 1].max

      (1..total_pages).each do |page|
        offset = (page - 1) * @topics_per_page
        topics = @db.topics(
          category_id: category_id,
          tag_name: tag_name,
          limit: @topics_per_page,
          offset: offset,
        )

        # Attach category and user to each topic
        topics.each do |t|
          t.category = @renderer.category_for(t.category_id)
          t.user = @users_by_id[t.user_id]
          t.tags = @db.tags_for_topic(t.id)
        end

        html = @renderer.render_topic_list(
          title: title,
          topics: topics,
          page: page,
          total_pages: total_pages,
          base_path: base_path,
          breadcrumbs: breadcrumbs,
          description: description,
          listing_category_id: category_id,
        )

        if page == 1
          write_file(File.join(output_base, "index.html"), html)
        else
          write_file(File.join(output_base, "page", page.to_s, "index.html"), html)
        end
      end
    end

    def generate_topic_pages
      total = @db.topic_count
      puts "  #{total} topics to generate"

      offset = 0
      generated = 0
      while offset < total
        topics = @db.topics(limit: 100, offset: offset)

        topics.each do |topic|
          generate_single_topic(topic)
          generated += 1
          print "\r  #{generated}/#{total} topics" if generated % 50 == 0 || generated == total
        end

        offset += 100
      end
      puts
    end

    def generate_single_topic(topic)
      topic.category = @renderer.category_for(topic.category_id)
      topic.user = @users_by_id[topic.user_id]
      topic.tags = @db.tags_for_topic(topic.id)

      post_count = @db.post_count_for_topic(topic.id)
      total_pages = [(post_count.to_f / @posts_per_page).ceil, 1].max

      (1..total_pages).each do |page|
        offset = (page - 1) * @posts_per_page
        posts = @db.posts_for_topic(topic.id, limit: @posts_per_page, offset: offset)

        # Attach user to each post and rewrite links in cooked HTML
        posts.each do |post|
          post.user = @users_by_id[post.user_id]
          post.cooked = @link_rewriter.rewrite(post.cooked) if post.cooked
        end

        html = @renderer.render_topic(
          topic: topic,
          posts: posts,
          page: page,
          total_pages: total_pages,
        )

        if page == 1
          write_file(File.join(topic.url, "index.html"), html)
        else
          write_file(File.join(topic.url, "#{page}.html"), html)
        end
      end
    end

    def generate_user_pages
      @users.each do |user|
        # Get user's recent topics
        recent_topics = @db.topics(limit: 10, offset: 0).select { |t| t.user_id == user.id }
        recent_topics.each do |t|
          t.category = @renderer.category_for(t.category_id)
          t.tags = @db.tags_for_topic(t.id)
        end

        html = @renderer.render_user(user: user, recent_topics: recent_topics)
        write_file(File.join(user.url, "index.html"), html)
      end
    end

    def generate_tag_pages
      @tags.each do |tag|
        puts "  Tag: #{tag.name}"

        generate_topic_list_pages(
          title: "Tagged: #{tag.name}",
          base_path: tag.url,
          output_base: tag.url,
          tag_name: tag.name,
          breadcrumbs: [{ name: "Tags", url: "/tags" }, { name: tag.name, url: nil }],
        )
      end
    end

    def generate_categories_index
      top_level = @categories.select(&:top_level?)
      html = @renderer.render_categories(top_level)
      write_file("/categories/index.html", html)
    end

    def generate_search_page
      html = @renderer.render_search
      write_file("/search/index.html", html)
    end

    def generate_404
      html = @renderer.render_404
      write_file("/404.html", html)
    end

    def category_breadcrumbs(category)
      crumbs = []
      crumbs << { name: "Categories", url: "/categories" }
      if category.parent
        crumbs << { name: category.parent.name, url: category.parent.url }
      end
      crumbs << { name: category.name, url: nil }
      crumbs
    end

    def write_file(relative_path, content)
      path = File.join(@output_path, relative_path)
      FileUtils.mkdir_p(File.dirname(path))
      File.write(path, content)
    end
  end
end
