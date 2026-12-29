module AwsS3WebsiteSync
  class Apply
    # Files with another extension are uploaded without a content type
    CONTENT_TYPES = {
      ".html"        => "text/html",
      ".css"         => "text/css",
      ".js"          => "text/javascript",
      ".mjs"         => "text/javascript",
      ".json"        => "application/json",
      ".map"         => "application/json",
      ".webmanifest" => "application/manifest+json",
      ".xml"         => "application/xml",
      ".txt"         => "text/plain",
      ".pdf"         => "application/pdf",
      ".wasm"        => "application/wasm",
      ".svg"         => "image/svg+xml",
      ".png"         => "image/png",
      ".jpg"         => "image/jpeg",
      ".jpeg"        => "image/jpeg",
      ".gif"         => "image/gif",
      ".webp"        => "image/webp",
      ".avif"        => "image/avif",
      ".ico"         => "image/x-icon",
      ".mp4"         => "video/mp4",
      ".webm"        => "video/webm",
      ".mp3"         => "audio/mpeg",
      ".woff"        => "font/woff",
      ".woff2"       => "font/woff2",
      ".ttf"         => "font/ttf",
      ".otf"         => "font/otf"
    }

    # path to changeset file
    def self.run(
      changeset_path:,
      aws_access_key_id:,
      aws_secret_access_key:,
      s3_bucket:,
      distribution_id:,
      caller_reference:,
      aws_default_region:,
      build_dir:,
      aws_session_token: nil,
      cache_control: nil,
      invalidation_paths: nil
    )
      json = File.read(changeset_path)
      data = JSON.parse(json)

      puts "---[ Apply ]------------------------------------------------------------"
      puts "ChangeSet: #{File.basename(changeset_path,'.json')}"
      puts ""
      puts "WebSync is performing operations:"

      items_delete = data.select{|t| t["action"] == "delete" }
      keys_delete  = items_delete.map{|t|t["path"]}

      items_create_or_update = data.select{|t| %{create update}.include?(t["action"]) }

      s3 = Aws::S3::Resource.new({
       region: aws_default_region,
       credentials: Aws::Credentials.new(
         aws_access_key_id,
         aws_secret_access_key,
         aws_session_token
        )
      })
      bucket = s3.bucket s3_bucket
      AwsS3WebsiteSync::Apply.delete bucket, keys_delete
      AwsS3WebsiteSync::Apply.create_or_update bucket, items_create_or_update, build_dir, cache_control
      AwsS3WebsiteSync::Apply.invalidate aws_access_key_id, aws_secret_access_key, aws_default_region, distribution_id, caller_reference, data, aws_session_token, invalidation_paths
    end

    def self.delete bucket, keys
      $logger.info "Apply.delete"
      return if keys.empty?
      puts "\t#{keys}"
      bucket.delete_objects({
        delete: { # required
          objects: keys.map{|t|{key: t}},
          quiet: false,
        }
      })
    end

    # files: [{key: '', path: ''}]
    # cache_control: anything that answers call(path) with a Cache-Control header, or nil for none
    def self.create_or_update bucket, files, build_dir, cache_control = nil
      pages_last(files).each do |data|
        puts "\t#{data["path"]}"

        file_path = build_dir + "/" + data["path"]
        file_path = file_path + ".html" if !!(data["path"] =~ /\./) == false

        file = File.open file_path
        md5 = Digest::MD5.hexdigest file.read
        md5 = Base64.encode64([md5].pack("H*")).strip

        attrs = {
          key: data["path"],
          body: IO.read(file),
          content_md5: md5
        }
        type = content_type data["path"]
        attrs[:content_type] = type if type
        cache = cache_control && cache_control.call(data["path"])
        attrs[:cache_control] = cache if cache
        # TEMP
        puts "Content Type Detected: #{attrs[:content_type]}"
        resp = bucket.put_object(attrs)
      end
    end

    # Without an extension it is a page, whose .html was removed
    def self.content_type path
      return "text/html" unless path.include?(".")
      CONTENT_TYPES[File.extname(path).downcase]
    end

    # The home page is the very last, so that no page asks for a file that isn't there yet
    def self.pages_last files
      files.sort_by.with_index do |data, i|
        path = data["path"]
        [path == "index.html" ? 2 : content_type(path) == "text/html" ? 1 : 0, i]
      end
    end

    # paths: what to invalidate, such as ["/*"], instead of only the changed files
    def self.invalidate aws_access_key_id, aws_secret_access_key, aws_default_region, distribution_id, caller_reference, files, aws_session_token = nil, paths = nil
      $logger.info "Apply.invalidate"
      items = files.select{|t| %w{create update delete}.include?(t["action"]) }
      items.map!{|t|
        # https://docs.aws.amazon.com/AmazonCloudFront/latest/DeveloperGuide/invalidation-specifying-objects.html
        "/" + t["path"]
      }

      # For React we need to invalidate both index.html and the root path /
      items.push "/"
      items = paths if paths

      puts "Invalidation Paths"
      puts items.inspect

      cloudfront = Aws::CloudFront::Client.new(
       region: aws_default_region,
       credentials: Aws::Credentials.new(
         aws_access_key_id,
         aws_secret_access_key,
         aws_session_token
        )
      )
      resp = cloudfront.create_invalidation({
        distribution_id: distribution_id, # required
        invalidation_batch: { # required
          paths: { # required
            quantity: items.count, # required
            items: items
          },
          caller_reference: caller_reference + "-#{Time.now.to_i}" # required
        }
      })
      if resp.is_a?(Seahorse::Client::Response)
        puts "Invalidation #{resp.invalidation.id} has been created. Please wait about 60 seconds for it to finish."
      else
        puts "ERROR"
      end
    end
  end
end
