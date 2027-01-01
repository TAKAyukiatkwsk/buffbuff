require 'thor'
require 'time'

require 'buffbuff/buffer_client'
require 'buffbuff/plain_text_template'

module Buffbuff
  class Command < Thor
    include Thor::Actions

    def self.exit_on_failure?
      true
    end

    def initialize(args = [], options = {}, config = {})
      super

      @template_dir_name = "templates"
      @template_ext = ".mustache"
      @app_root_dir = config[:app_path] || File.expand_path("../../", File.dirname(__FILE__))
      @template_dir = File.join(@app_root_dir, @template_dir_name)
    end

    desc 'list', 'List templates'
    def list
      templates = Dir.glob("#{@template_dir}/*#{@template_ext}")
        .map {|f| File.basename(f, @template_ext) }

      if templates.empty?
        say("There is no template files in templates directory.", color = :red)
      else
        templates.each {|t| say t }
      end
    end

    desc 'post', 'Post to Buffer'
    method_options :d => :string, :args => :array
    def post(template)
      due_at = parse_due_at(options[:d])

      # check template
      template_file = "#{@template_dir}/#{template}#{@template_ext}"
      unless File.exist?(template_file)
        say("Invalid template name: #{template}. Please check template directory.", color = :red)
        exit 1
      end

      # apply option args to template and generate body
      view = PlainTextTemplate.new
      view.template_file = template_file
      parsed_args = parse_post_args(options[:args])
      parsed_args.each do |key, value|
        view[key.to_sym] = value
      end
      body = view.render

      client = BufferClient.new
      channels = client.channels
      if channels.empty?
        say("There is no channel to post in your Buffer account.", color = :red)
        exit 1
      end

      say("----------------------------------------")
      say(body)
      say("----------------------------------------")
      say(due_at ? "Will be scheduled at: #{options[:d]}" : "Will be posted immediately")
      say("Will be posted to:")
      channels.each { |channel| say("  - #{channel}") }
      unless yes?("Continue to post Buffer with this body? [y/n]", color = :cyan)
        exit 0
      end

      # request Buffer API
      say("Processing to post Buffer...", color = :cyan)
      # Buffer API accepts one channel per request, so some of them may fail
      results = channels.map { |channel| post_to_channel(client, channel, body, due_at) }
      if results.all?
        say("Succeeded to post Buffer!", color = :green)
      else
        say("Failed to post to #{results.count(false)} of #{results.size} channels.", color = :red)
        exit 1
      end
    rescue BufferClient::Error => e
      say("Failed to post Buffer! Error message:", color = :red)
      say(e.message)
      exit 1
    end

    private
    def parse_post_args(args)
      Array(args).map { |arg|
        key, value = arg.split('=', 2)
        if key.to_s.empty? || value.nil?
          say("Invalid argument: #{arg}. Please specify it as key=value.", color = :red)
          exit 1
        end
        [key, value]
      }.to_h
    end

    def post_to_channel(client, channel, body, due_at)
      raise BufferClient::Error, "This channel is disconnected. Please reconnect it on Buffer." if channel.disconnected?

      client.create_post(channel, text: body, due_at: due_at)
      note = channel.notification_only? ? " - Buffer app will remind you to publish it by hand" : ""
      say("  OK: #{channel}#{note}", color = :green)
      true
    rescue BufferClient::Error => e
      say("  NG: #{channel} - #{e.message}", color = :red)
      false
    end

    def parse_due_at(value)
      value && Time.iso8601(value)
    rescue ArgumentError
      say("Invalid date: #{value}. Please specify it as ISO 8601 (e.g. 2018-12-01T19:00:00+09:00).", color = :red)
      exit 1
    end
  end
end
