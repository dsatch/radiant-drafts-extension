module RadiantDrafts
  # What the page form sent, keeping only what a change can include. The rest
  # is left out before it reaches the page: Radiant saves some of it, such as
  # the groups that may see the page, as soon as it's assigned.
  class SentPage
    def initialize(params, page, base)
      @params = params.is_a?(ActionController::Parameters) ? params.to_unsafe_h : {}
      @page, @base = page, base
    end

    def attributes
      sent = @params.slice(*Snapshot::DETAILS)
      sent.delete("published_at") if same_day?(sent["published_at"])
      Snapshot::RECORDS.each_value { |records| sent["#{records}_attributes"] = records_sent(records) }
      sent.compact
    end

    private

    # The form shows a date without its time, so the time would be lost.
    def same_day?(sent)
      return false if sent.blank? || @base["published_at"].blank?

      Time.zone.parse(sent)&.to_date == Time.zone.parse(@base["published_at"]).to_date
    rescue ArgumentError
      false
    end

    # A part removed from the page since its form was opened is sent as a new
    # one, so that a change to it isn't lost.
    def records_sent(name)
      sent = @params["#{name}_attributes"] or return
      model = @page.public_send(name).klass
      ids = @page.public_send(name).map { _1.id.to_s }
      kept = model.column_names - Snapshot::NOT_KEPT + %w[id _destroy]
      (sent.is_a?(Hash) ? sent.values : sent).map do |record|
        record = record.slice(*kept)
        ids.include?(record["id"].to_s) ? record : record.except("id")
      end
    end
  end
end
