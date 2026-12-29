module AwsS3WebsiteSync
  class Runner
    def self.run(
      aws_access_key_id:,
      aws_secret_access_key:,
      aws_default_region:,
      s3_bucket:,
      auto_approve:,
      distribution_id:,
      build_dir:,
      output_changset_path:,
      ignore_files:,
      silent:,
      aws_session_token: nil,
      delete_removed: true,
      cache_control: nil,
      invalidation_paths: nil
    )
      $logger.info "Runner.run"
      AwsS3WebsiteSync::Plan.run(
        output_changeset_path: output_changset_path,
        build_dir: build_dir,
        aws_access_key_id: aws_access_key_id,
        aws_secret_access_key: aws_secret_access_key,
        s3_bucket: s3_bucket,
        aws_default_region: aws_default_region,
        ignore_files: ignore_files,
        aws_session_token: aws_session_token,
        delete_removed: delete_removed
      )
      AwsS3WebsiteSync::Preview.run(
        changeset_path: output_changset_path,
        silent: silent
      )

      json = File.read output_changset_path
      data = JSON.parse json
      items = data.select{|t| %w{create update delete}.include?(t["action"]) }

      if items.count.zero?
        puts "no changes to apply, quitting....."
      else
        puts "Execute the plan? Type: yes or no"
        if auto_approve == "true"
          AwsS3WebsiteSync::Apply.run(
            changeset_path: output_changset_path,
            build_dir: build_dir,
            aws_access_key_id: aws_access_key_id,
            aws_secret_access_key: aws_secret_access_key,
            s3_bucket: s3_bucket,
            aws_default_region: aws_default_region,
            distribution_id: distribution_id,
            caller_reference:  File.basename(output_changset_path,'.json'),
            aws_session_token: aws_session_token,
            cache_control: cache_control,
            invalidation_paths: invalidation_paths
          )
        else
          print "> "
          case (STDIN.gets.chomp)
          when 'yes'
            AwsS3WebsiteSync::Apply.run(
              changeset_path: output_changset_path,
              build_dir: build_dir,
              aws_access_key_id: aws_access_key_id,
              aws_secret_access_key: aws_secret_access_key,
              s3_bucket: s3_bucket,
              aws_default_region: aws_default_region,
              distribution_id: distribution_id,
              caller_reference:  File.basename(output_changset_path,'.json'),
              aws_session_token: aws_session_token,
              cache_control: cache_control,
              invalidation_paths: invalidation_paths
            )
          when 'no'
            puts "quitting...."
          end
        end
      end
    end
  end
end
