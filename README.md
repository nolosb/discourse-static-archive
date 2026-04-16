# Discourse Static Archive

Generate a read-only static HTML archive from a Discourse PostgreSQL database. No Rails, Ember, Redis, or Sidekiq required to serve — just static files on any web server.

## What it does

Connects directly to a Discourse PostgreSQL database, reads all public content, and generates a complete static site with:

- **Homepage** with latest topics
- **Category pages** with topic listings
- **Topic pages** with full post content (uses Discourse's pre-rendered `cooked` HTML)
- **Tag pages** with filtered topic listings
- **User profile pages**
- **Categories index**
- **Search page** (via Pagefind)
- **Pagination** for all listing and topic pages

The generated archive preserves Discourse's URL structure (`/t/slug/id`, `/c/slug/id`, `/u/username`) so existing links continue to work.

## Requirements

- Ruby 3.x
- PostgreSQL `pg` gem
- Access to a Discourse PostgreSQL database

## Setup

```bash
# Install dependencies
bundle install

# Copy and edit the config file
cp config.yml.example config.yml
```

Edit `config.yml` with your database connection details:

```yaml
database:
  name: discourse          # Database name
  host: localhost           # PostgreSQL host
  port: 5432
  user: discourse           # Database user
  password: ""              # Database password

output:
  path: ./output            # Where to write the static site
  base_url: ""              # Base URL prefix (leave empty for relative URLs)

discourse:
  uploads_path: ""          # Path to Discourse public/uploads/ directory
  site_domain: ""           # Original site domain (for rewriting absolute URLs)

pagination:
  topics_per_page: 30
  posts_per_page: 20
```

## Usage

### Generate the archive

```bash
ruby bin/generate
```

Or pass options directly (overrides config.yml):

```bash
ruby bin/generate \
  --db discourse \
  --host localhost \
  --user discourse \
  --password secret \
  --output ./output
```

### Preview locally

```bash
python3 -m http.server 8888 -d output
# Open http://localhost:8888
```

### Build search index (optional)

After generating the archive, build a client-side search index with [Pagefind](https://pagefind.app/):

```bash
npx pagefind --site ./output
```

### Avatars

By default, avatars are rendered as colored letter initials. To use uploaded avatar images:

```yaml
# config.yml
discourse:
  avatars: images
  uploads_path: /path/to/discourse/uploads
```

Or via CLI:

```bash
ruby bin/generate --avatars images --uploads-path /path/to/uploads
```

If `uploads_path` is not set, avatar URLs reference the original paths directly (works if uploads are on a CDN or the original site is still accessible).

For Docker-based Discourse instances, copy uploads first:

```bash
docker cp <container-name>:/var/www/discourse/public/uploads/default /tmp/discourse-uploads/
ruby bin/generate --avatars images --uploads-path /tmp/discourse-uploads
```

### Deploying to GitHub Pages

GitHub Pages serves from a subdirectory (`https://user.github.io/repo-name/`), so all links need a base URL prefix. Use two branches to keep local and deployed versions separate:

```bash
# 1. Initialize a git repo in the output directory
cd output
git init
git remote add origin git@github.com:user/repo-name.git

# 2. Commit the local version on main (no prefix)
ruby bin/generate
cd output && git add -A && git commit -m "Local version" && cd ..

# 3. Create a github-pages branch with the base URL prefix
ruby bin/generate --base-url /repo-name
cd output && git checkout -b github-pages
git add -A && git commit -m "GitHub Pages version" && git push -u origin github-pages

# 4. Switch back to main and regenerate for local use
git checkout main && cd ..
ruby bin/generate
```

In your GitHub repo settings, set Pages to deploy from the **`github-pages`** branch.

To redeploy after changes:

```bash
ruby bin/generate --base-url /repo-name
cd output && git checkout github-pages && git add -A && git commit -m "Update" && git push
git checkout main && cd .. && ruby bin/generate
```

### All CLI options

```
-c, --config FILE          Configuration file (default: config.yml)
-d, --db NAME              Database name
-H, --host HOST            Database host (default: localhost)
-P, --port PORT            Database port (default: 5432)
-U, --user USER            Database user
-W, --password PASS        Database password
-o, --output PATH          Output directory (default: ./output)
-u, --uploads-path PATH    Path to Discourse uploads directory
-b, --base-url URL         Base URL for generated links
    --topics-per-page N    Topics per page (default: 30)
    --posts-per-page N     Posts per page (default: 20)
    --site-domain DOMAIN   Original site domain for link rewriting
    --avatars MODE         Avatar mode: 'letters' (default) or 'images'
-h, --help                 Show help
```

## How it works

1. **Connects** to the Discourse PostgreSQL database using the `pg` gem
2. **Queries** public topics, posts, categories, users, tags, and site settings directly via SQL
3. **Renders** HTML pages using ERB templates with a clean, modern design
4. **Copies** static assets (CSS, JS) to the output directory
5. **Rewrites** internal Discourse links in post content to point to static archive paths

Posts are stored in Discourse's database with pre-rendered HTML in the `cooked` column, so no Markdown processing is needed — the archive extracts this HTML directly.

## Project structure

```
discourse-static-archive/
├── bin/generate              # CLI entry point
├── lib/
│   ├── archive.rb            # Top-level module
│   └── archive/
│       ├── generator.rb      # Main orchestrator
│       ├── database.rb       # PostgreSQL queries
│       ├── models.rb         # Data structs (Topic, Post, Category, User, Tag)
│       ├── renderer.rb       # ERB template rendering + view helpers
│       ├── asset_pipeline.rb # CSS/asset copying
│       └── link_rewriter.rb  # Rewrite Discourse URLs in cooked HTML
├── templates/                # ERB templates for each page type
│   ├── layout.html.erb       # Page shell (header, nav, footer)
│   ├── topic.html.erb        # Topic page with post stream
│   ├── topic_list.html.erb   # Topic listing (homepage, category, tag)
│   ├── categories.html.erb   # Categories index
│   ├── user.html.erb         # User profile
│   ├── search.html.erb       # Search page (Pagefind)
│   └── 404.html.erb          # Not found
├── assets/
│   ├── css/                  # Stylesheets
│   └── js/                   # Minimal client-side JS
├── config.yml.example        # Example configuration
└── Gemfile
```

## Output structure

```
output/
├── index.html                    # Homepage (latest topics)
├── categories/index.html         # Categories index
├── c/{slug}/{id}/index.html      # Category pages
├── t/{slug}/{id}/index.html      # Topic pages
├── t/{slug}/{id}/2.html          # Paginated topic pages
├── u/{username}/index.html       # User profiles
├── tag/{name}/index.html         # Tag pages
├── search/index.html             # Search
├── 404.html
├── assets/                       # CSS and JS
└── uploads/                      # Copied uploads (if configured)
```

## What's included

- Clean, modern light design — not a Discourse theme clone
- Responsive layout (desktop, tablet, mobile)
- Archive banner on the homepage
- Category badges with colored square bullets
- Pin indicators (respects global vs. category-only pins)
- Post metadata (author, date, likes, reply indicators)
- Schema.org structured data
- Pagination for all pages

## Connecting to a Discourse Docker container

If your Discourse runs in a Docker container:

```bash
# Find the container IP
docker inspect <container-name> --format '{{range .NetworkSettings.Networks}}{{.IPAddress}}{{end}}'

# Set a password for the discourse user (inside the container)
docker exec <container-name> bash -c "sudo -u postgres psql -c \"ALTER USER discourse WITH PASSWORD 'discourse'\""

# Use that IP and password in config.yml
```
