https://rubygems.org/gems/aws_s3_website_sync

## AWS S3 Website Sync

This is a tool to sync a folder from your local developer enviroment to your S3 Bucket and then invalidate the CloudFront cache.


## How to use

### Create Gemfile and install

Create a `Gemfile` that installs the gem:

```rb
source 'https://rubygems.org'

git_source(:github) do |repo_name|
  repo_name = "#{repo_name}/#{repo_name}" unless repo_name.include?("/")
  "https://github.com/#{repo_name}.git"
end

gem 'rake'
gem 'aws_s3_website_sync', tag: '1.0.1'
gem 'dotenv', groups: [:development, :test]
```

The proceed to install the required gems:

```sh
bundle install
```

### Create Rakefile and run sync

Create a `Rakefile` with the following:

```rb
require 'aws_s3_website_sync'
require 'dotenv'

task :sync do
  puts "sync =="
  AwsS3WebsiteSync::Runner.run(
    aws_access_key_id:     ENV["AWS_ACCESS_KEY_ID"],
    aws_secret_access_key: ENV["AWS_SECRET_ACCESS_KEY"],
    aws_default_region:    ENV["AWS_DEFAULT_REGION"],
    s3_bucket:             ENV["S3_BUCKET"],
    distribution_id:       ENV["CLOUDFRONT_DISTRUBTION_ID"],
    build_dir:             ENV["BUILD_DIR"],
    output_changset_path:  ENV["OUTPUT_CHANGESET_PATH"],
    auto_approve:          ENV["AUTO_APPROVE"],
    silent: "ignore,no_change",
    ignore_files: [
      'stylesheets/index',
      'android-chrome-192x192.png',
      'android-chrome-256x256.png',
      'apple-touch-icon-precomposed.png',
      'apple-touch-icon.png',
      'site.webmanifest',
      'error.html',
      'favicon-16x16.png',
      'favicon-32x32.png',
      'favicon.ico',
      'robots.txt',
      'safari-pinned-tab.svg'
    ]
  )
end
```

Then to proceed to sync you just type:

```sh
bundle exec rake sync
```

### Options

`Runner.run` also takes these. Without them it works as before.

| Option | What it does |
|---|---|
| `aws_session_token` | Signs in with temporary credentials, such as the ones GitHub Actions gets from an AWS role. |
| `delete_removed` | `false` keeps the files in the bucket that are no longer in the build folder. The default, `true`, deletes them. |
| `cache_control` | Sets the `Cache-Control` header of each file that is uploaded. |
| `invalidation_paths` | What to clear from the CloudFront cache, such as `["/*"]`. By default only the changed files and `/`. |

```rb
aws_session_token:  ENV["AWS_SESSION_TOKEN"],
delete_removed:     false,
cache_control:      ->(path) { path.include?(".") ? "public, max-age=3600" : "no-cache" },
invalidation_paths: ["/*"],
```

Pages are uploaded after all other files, and `index.html` as the last one.

## Tests

```sh
bundle exec rake test
```

## Releases

Merging a pull request into `main` tags a new version, with `.github/workflows/release.yml`. The last number goes up by itself. For a larger step, such as `1.1.0`, set it in `lib/aws_s3_website_sync/version.rb` in the pull request.

Websites get the new version when they change the `tag` in their `Gemfile`.
