require 'minitest/autorun'
require 'tmpdir'
require 'aws_s3_website_sync'

$logger.level = Logger::ERROR

# Runs the whole sync against a fake AWS, and looks at the requests it would send
class SyncTest < Minitest::Test
  FILES = {
    'index.html' => '<p>home</p>', 'about.html' => '<p>about</p>', 'same.css' => 'same', 'app.js' => 'js',
    'data/courses.json' => '{}', 'images/logo.png' => 'png', 'images/photo.JPG' => 'jpg', 'font.xyz' => 'unknown'
  }

  def setup
    @requests = []
    log = ->(answer) { ->(context) { @requests << [context.operation_name, context.params, context.config.credentials]; answer } }
    listed = [['same.css', 'same'], ['about', 'old'], ['gone.js', 'gone']]
      .map { |key, body| { key: key, etag: %("#{Digest::MD5.hexdigest body}") } }
    Aws.config[:s3] = { stub_responses: { list_objects_v2: log.({ contents: listed, is_truncated: false }), put_object: log.({}), delete_objects: log.({}) } }
    Aws.config[:cloudfront] = { stub_responses: { create_invalidation: log.({ invalidation: {
      id: 'I1', status: 'InProgress', create_time: Time.now, invalidation_batch: { paths: { quantity: 1, items: ['/'] }, caller_reference: 'x' }
    } }) } }
  end

  def teardown = Aws.config.clear

  def sync(**options)
    Dir.mktmpdir do |dir|
      FILES.each { |path, body| FileUtils.mkdir_p File.dirname("#{dir}/build/#{path}"); File.write "#{dir}/build/#{path}", body }
      capture_io do
        AwsS3WebsiteSync::Runner.run(
          aws_access_key_id: 'key', aws_secret_access_key: 'secret', aws_default_region: 'us-east-1', s3_bucket: 'bucket',
          distribution_id: 'D1', build_dir: "#{dir}/build", output_changset_path: "#{dir}/output/changeset.json",
          auto_approve: 'true', silent: 'ignore,no_change', ignore_files: [], **options
        )
      end
    end
  end

  def sent(name) = @requests.select { |operation, _| operation == name }.map { |request| request[1] }
  def uploads = sent(:put_object).to_h { |params| [params[:key], params] }

  def test_the_old_settings_work_as_before
    sync
    assert_equal FILES.keys.map { |f| f == 'about.html' ? 'about' : f }.sort - ['same.css'], uploads.keys.sort
    assert_equal [{ key: 'gone.js' }], sent(:delete_objects).first[:delete][:objects]
    assert uploads.values.none? { |params| params.key?(:cache_control) }
    items = sent(:create_invalidation).first[:invalidation_batch][:paths][:items]
    assert_equal ['/', '/about', '/app.js', '/data/courses.json', '/font.xyz', '/gone.js', '/images/logo.png', '/images/photo.JPG', '/index.html'], items.sort
    assert @requests.all? { |_, _, credentials| credentials.credentials.session_token.nil? }
  end

  def test_content_types
    sync
    types = uploads.transform_values { |params| params[:content_type] }
    assert_equal({ 'index.html' => 'text/html', 'about' => 'text/html', 'app.js' => 'text/javascript', 'data/courses.json' => 'application/json',
                   'images/logo.png' => 'image/png', 'images/photo.JPG' => 'image/jpeg', 'font.xyz' => nil }, types)
  end

  def test_pages_go_last_and_the_home_page_as_the_very_last
    sync
    assert_equal ['about', 'index.html'], uploads.keys.last(2)
  end

  def test_keeps_removed_files
    sync delete_removed: false
    assert_empty sent(:delete_objects)
    refute_includes sent(:create_invalidation).first[:invalidation_batch][:paths][:items], '/gone.js'
  end

  def test_temporary_credentials_are_used_for_every_request
    sync aws_session_token: 'session'
    assert_equal %i[create_invalidation delete_objects list_objects_v2 put_object], @requests.map(&:first).uniq.sort
    assert @requests.all? { |_, _, credentials| credentials.credentials.session_token == 'session' }
  end

  def test_cache_control
    sync cache_control: ->(path) { 'no-cache' if path == 'about' }
    assert_equal 'no-cache', uploads['about'][:cache_control]
    refute uploads['app.js'].key?(:cache_control)
  end

  def test_invalidation_paths
    sync invalidation_paths: ['/*']
    assert_equal({ quantity: 1, items: ['/*'] }, sent(:create_invalidation).first[:invalidation_batch][:paths])
  end
end
