module Buffbuff
  class BufferClient
    class Channel
      # Channels that cannot receive posts via the API
      UNSUPPORTED_SERVICES = %w[startPage whatsapp].freeze

      attr_reader :id, :service, :name, :type, :organization

      def initialize(id:, service:, name:, type:, organization: nil, disconnected: false)
        @id = id
        @service = service
        @name = name
        @type = type
        @organization = organization
        @disconnected = disconnected
      end

      def supported?
        !UNSUPPORTED_SERVICES.include?(service)
      end

      def disconnected?
        @disconnected
      end

      # Some channels only accept reminders, which a person then publishes by hand
      def notification_only?
        (service == "instagram" && type == "profile") || (service == "facebook" && type == "group")
      end

      def to_s
        organization ? "#{service} (#{name}) in #{organization}" : "#{service} (#{name})"
      end
    end
  end
end
