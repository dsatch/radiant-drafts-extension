module RadiantDrafts
  # Shows a page that isn't as the site has it, inside a frame on an admin
  # screen.
  module ClosedOff
    private

    # Item is a change, or a version from a page's history.
    def draw_closed_off(item, on: nil, by_assistant: false)
      Preview.new(item, request, response).draw(on)
      self.response_body = response.body
      close_off(by_assistant)
    rescue StandardError => error
      logger.error("Previewing #{item.class.name.demodulize} #{item.id}: #{error.class}: #{error.message}") unless error.is_a?(Preview::NothingToShow)
      self.response_body = nil
      render plain: t("radiant_drafts.#{error.is_a?(Preview::NothingToShow) ? 'nothing_to_preview' : 'no_preview'}"), status: :ok
      close_off(by_assistant)
    end

    # The page can have words in it that nobody who's logged in has approved.
    # Nothing in it can run, send a form, or open anything outside its frame.
    def close_off(by_assistant)
      response.headers.delete("Location")
      response.headers["Content-Security-Policy"] = "sandbox allow-same-origin; script-src 'none'; form-action 'none'; object-src 'none'; frame-ancestors 'self'"
      # A picture's address could carry what an assistant has read to another
      # site, as soon as somebody looks at the preview.
      response.headers["Content-Security-Policy"] += "; default-src 'self' data: 'unsafe-inline'" if by_assistant
      response.headers["X-Content-Type-Options"] = "nosniff"
      response.headers["Cache-Control"] = "no-store"
      response.status = 200 if response.status.between?(300, 399)
    end

    # Nor can a preview take its frame to another site.
    def not_kept
      response.headers["Cache-Control"] = "no-store"
      response.headers["Content-Security-Policy"] = "frame-src 'self'" unless request.content_security_policy
    end
  end
end
