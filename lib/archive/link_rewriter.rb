# frozen_string_literal: true

module Archive
  class LinkRewriter
    # Matches Discourse internal URLs in cooked HTML
    TOPIC_URL = %r{href="(/t/[^"]+/(\d+))(?:/(\d+))?"}
    CATEGORY_URL = %r{href="(/c/[^"]+)"}
    USER_URL = %r{href="(/u/[^"]+)"}

    def initialize(base_url: "", site_domain: nil)
      @base_url = base_url.chomp("/")
      @site_domain = site_domain
    end

    def rewrite(html, post_pages: {})
      return html if html.nil? || html.empty?

      result = html.dup

      # Strip absolute site domain from URLs if known
      if @site_domain
        result.gsub!(%r{href="https?://#{Regexp.escape(@site_domain)}(/[^"]*)"}) do
          %{href="#{$1}"}
        end
      end

      # Rewrite topic URLs: /t/slug/123 → /t/slug/123/index.html
      # and /t/slug/123/5 → /t/slug/123/page.html#post_5
      result.gsub!(TOPIC_URL) do
        full_path = $1
        topic_id = $2.to_i
        post_number = $3&.to_i

        if post_number && post_number > 1
          # Calculate which page this post is on
          page = page_for_post(post_number, post_pages[topic_id])
          if page && page > 1
            %{href="#{@base_url}#{full_path.sub(%r{/\d+$}, "")}/#{page}.html#post_#{post_number}"}
          else
            %{href="#{@base_url}#{full_path.sub(%r{/\d+$}, "")}/index.html#post_#{post_number}"}
          end
        else
          %{href="#{@base_url}#{full_path}/index.html"}
        end
      end

      # Rewrite category URLs
      result.gsub!(CATEGORY_URL) do
        %{href="#{@base_url}#{$1}/index.html"}
      end

      # Rewrite user URLs
      result.gsub!(USER_URL) do
        %{href="#{@base_url}#{$1}/index.html"}
      end

      result
    end

    private

    def page_for_post(post_number, posts_per_page)
      posts_per_page ||= 20
      ((post_number - 1) / posts_per_page) + 1
    end
  end
end
