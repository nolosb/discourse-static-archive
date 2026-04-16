# frozen_string_literal: true

require "erb"
require "cgi"

module Archive
  class Renderer
    TEMPLATES_DIR = File.join(ROOT, "templates")

    def initialize(site_settings:, categories:, tags:, base_url: "")
      @site_settings = site_settings
      @categories = categories
      @categories_by_id = categories.each_with_object({}) { |c, h| h[c.id] = c }
      @tags = tags
      @base_url = base_url.chomp("/")
      @template_cache = {}
    end

    def render_topic(topic:, posts:, page:, total_pages:)
      render_layout(
        title: topic.title,
        page_class: "topic-page",
        breadcrumbs: topic_breadcrumbs(topic),
      ) do
        render_template("topic",
          topic: topic,
          posts: posts,
          page: page,
          total_pages: total_pages,
        )
      end
    end

    def render_topic_list(title:, topics:, page:, total_pages:, base_path:, breadcrumbs: [], description: nil, listing_category_id: nil)
      render_layout(
        title: title,
        page_class: "topic-list-page",
        breadcrumbs: breadcrumbs,
      ) do
        render_template("topic_list",
          title: title,
          description: description,
          topics: topics,
          page: page,
          total_pages: total_pages,
          base_path: base_path,
          listing_category_id: listing_category_id,
        )
      end
    end

    def render_categories(categories)
      render_layout(
        title: "Categories",
        page_class: "categories-page",
        breadcrumbs: [{ name: "Categories", url: nil }],
      ) do
        render_template("categories", categories: categories)
      end
    end

    def render_user(user:, recent_topics: [])
      render_layout(
        title: user.display_name,
        page_class: "user-page",
        breadcrumbs: [{ name: user.username, url: nil }],
      ) do
        render_template("user", user: user, recent_topics: recent_topics)
      end
    end

    def render_search
      render_layout(
        title: "Search",
        page_class: "search-page",
        breadcrumbs: [{ name: "Search", url: nil }],
      ) do
        render_template("search")
      end
    end

    def render_404
      render_layout(title: "Not Found", page_class: "error-page") do
        render_template("404")
      end
    end

    # Helper methods available in templates

    def h(text)
      CGI.escapeHTML(text.to_s)
    end

    def category_for(id)
      @categories_by_id[id]
    end

    def category_badge(category)
      return "" unless category
      color = category.color || "0088cc"
      text_color = category.text_color || "ffffff"
      name = h(category.name)
      url = url_for(category.url)

      %(<a href="#{url}" class="category-badge" style="--cat-color: ##{color}"><span class="category-bullet" aria-hidden="true"></span>#{name}</a>)
    end

    def tag_badge(tag_name)
      url = url_for("/tag/#{tag_name}")
      %(<a href="#{url}" class="tag-badge">#{h(tag_name)}</a>)
    end

    def avatar_html(user, size: 48)
      if user.nil?
        return %(<span class="avatar avatar--letter" style="--avatar-color: #999; width: #{size}px; height: #{size}px">?</span>)
      end

      if user.avatar_url
        %(<img src="#{url_for(user.avatar_url)}" alt="#{h(user.username)}" class="avatar avatar--image" width="#{size}" height="#{size}" loading="lazy">)
      else
        letter = h(user.avatar_letter)
        color = user.avatar_color
        %(<span class="avatar avatar--letter" style="--avatar-color: ##{color}; width: #{size}px; height: #{size}px">#{letter}</span>)
      end
    end

    def user_link(user)
      return "Unknown" unless user
      url = url_for(user.url)
      %(<a href="#{url}" class="user-link">#{h(user.display_name)}</a>)
    end

    def format_date(date)
      return "" unless date
      date = Time.parse(date.to_s) unless date.is_a?(Time)
      date.strftime("%b %-d, %Y")
    end

    def format_datetime(date)
      return "" unless date
      date = Time.parse(date.to_s) unless date.is_a?(Time)
      date.strftime("%b %-d, %Y %-I:%M %p")
    end

    def format_number(n)
      return "0" unless n
      n = n.to_i
      if n >= 10_000
        "#{(n / 1000.0).round(1)}k"
      elsif n >= 1_000
        "#{(n / 1000.0).round(1)}k"
      else
        n.to_s
      end
    end

    def url_for(path)
      return "" unless path
      "#{@base_url}#{path}"
    end

    def pagination_url(base_path, page)
      if page == 1
        url_for("#{base_path}/index.html")
      else
        url_for("#{base_path}/page/#{page}/index.html")
      end
    end

    def topic_page_url(topic, page)
      if page == 1
        url_for("#{topic.url}/index.html")
      else
        url_for("#{topic.url}/#{page}.html")
      end
    end

    def time_ago(date)
      return "" unless date
      date = Time.parse(date.to_s) unless date.is_a?(Time)
      diff = Time.now - date

      if diff < 60
        "just now"
      elsif diff < 3600
        "#{(diff / 60).to_i}m ago"
      elsif diff < 86_400
        "#{(diff / 3600).to_i}h ago"
      elsif diff < 86_400 * 30
        "#{(diff / 86_400).to_i}d ago"
      elsif diff < 86_400 * 365
        "#{(diff / (86_400 * 30)).to_i}mo ago"
      else
        "#{(diff / (86_400 * 365)).to_i}y ago"
      end
    end

    private

    def render_layout(title:, page_class: "", breadcrumbs: [])
      content = yield
      render_template("layout",
        title: title,
        page_class: page_class,
        breadcrumbs: breadcrumbs,
        content: content,
        site: @site_settings,
        categories: @categories.select(&:top_level?),
        tags: @tags,
      )
    end

    def render_template(name, **locals)
      template = load_template(name)
      b = binding
      locals.each { |k, v| b.local_variable_set(k, v) }
      template.result(b)
    end

    def load_template(name)
      @template_cache[name] ||= begin
        path = File.join(TEMPLATES_DIR, "#{name}.html.erb")
        ERB.new(File.read(path), trim_mode: "-")
      end
    end

    def topic_breadcrumbs(topic)
      crumbs = []
      cat = category_for(topic.category_id)
      if cat
        if cat.parent
          crumbs << { name: cat.parent.name, url: cat.parent.url }
        end
        crumbs << { name: cat.name, url: cat.url }
      end
      crumbs << { name: topic.title, url: nil }
      crumbs
    end

    def render_partial(name, **locals)
      render_template("_#{name}", **locals)
    end
  end
end
