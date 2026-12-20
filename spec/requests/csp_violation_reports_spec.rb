require "rails_helper"

RSpec.describe CspViolationReportsController, type: :request do
  let(:csp_report_payload) do
    {
      "csp-report" => {
        "document-uri" => "https://example.com/",
        "referrer" => "",
        "violated-directive" => "script-src-elem",
        "effective-directive" => "script-src-elem",
        "original-policy" => "default-src 'self'; report-uri /csp_violation_reports",
        "disposition" => "report",
        "blocked-uri" => "https://evil.example.com/xss.js",
        "status-code" => 200,
        "script-sample" => ""
      }
    }
  end

  let(:reports_api_payload) do
    [
      {
        "age" => 10,
        "body" => {
          "blockedURL" => "https://evil.example.com/xss.js",
          "disposition" => "report",
          "documentURL" => "https://example.com/",
          "effectiveDirective" => "script-src-elem",
          "originalPolicy" => "default-src 'self'; report-to csp-endpoint",
          "referrer" => "",
          "statusCode" => 200
        },
        "type" => "csp-violation",
        "url" => "https://example.com/",
        "user_agent" => "Mozilla/5.0"
      }
    ]
  end

  describe "POST /csp_violation_reports" do
    context "with application/csp-report body" do
      it "returns 204 No Content" do
        post csp_violation_reports_path,
             params: csp_report_payload.to_json,
             headers: { "CONTENT_TYPE" => "application/csp-report" }

        expect(response).to have_http_status(:no_content)
      end

      it "forwards the violation to Sentry" do
        expect(Sentry).to receive(:capture_message).with(
          "CSP violation: script-src-elem",
          hash_including(level: :warning, extra: hash_including("blocked-uri" => "https://evil.example.com/xss.js"))
        )

        post csp_violation_reports_path,
             params: csp_report_payload.to_json,
             headers: { "CONTENT_TYPE" => "application/csp-report" }
      end

      it "accepts content type with parameters (charset)" do
        post csp_violation_reports_path,
             params: csp_report_payload.to_json,
             headers: { "CONTENT_TYPE" => "application/csp-report; charset=utf-8" }

        expect(response).to have_http_status(:no_content)
      end

      context "when the violation originates from a browser extension" do
        context "when the source-file is a browser extension" do
          let(:csp_report_payload) do
            { "csp-report" => { "violated-directive" => "script-src", "blocked-uri" => "eval", "source-file" => "chrome-extension" } }
          end

          it "ignores the report" do
            expect(Sentry).not_to receive(:capture_message)

            post csp_violation_reports_path,
                 params: csp_report_payload.to_json,
                 headers: { "CONTENT_TYPE" => "application/csp-report" }

            expect(response).to have_http_status(:no_content)
          end
        end

        CspViolationReportsController::EXTENSION_SCHEMES.each do |scheme|
          context "when the blocked-uri uses the #{scheme} scheme" do
            let(:csp_report_payload) do
              { "csp-report" => { "violated-directive" => "script-src", "blocked-uri" => "#{scheme}://abcdef/inject.js" } }
            end

            it "ignores the report" do
              expect(Sentry).not_to receive(:capture_message)

              post csp_violation_reports_path,
                   params: csp_report_payload.to_json,
                   headers: { "CONTENT_TYPE" => "application/csp-report" }

              expect(response).to have_http_status(:no_content)
            end
          end
        end
      end

      context "when effective-directive and violated-directive are both missing" do
        let(:csp_report_payload) do
          { "csp-report" => { "document-uri" => "https://example.com/", "blocked-uri" => "inline" } }
        end

        it "falls back to 'unknown' in the Sentry title" do
          expect(Sentry).to receive(:capture_message).with("CSP violation: unknown", anything)

          post csp_violation_reports_path,
               params: csp_report_payload.to_json,
               headers: { "CONTENT_TYPE" => "application/csp-report" }
        end
      end
    end

    context "with application/reports+json body" do
      it "returns 204 No Content" do
        post csp_violation_reports_path,
             params: reports_api_payload.to_json,
             headers: { "CONTENT_TYPE" => "application/reports+json" }

        expect(response).to have_http_status(:no_content)
      end

      it "forwards each csp-violation report to Sentry" do
        expect(Sentry).to receive(:capture_message).with(
          "CSP violation: script-src-elem",
          hash_including(level: :warning, extra: hash_including("blockedURL" => "https://evil.example.com/xss.js"))
        )

        post csp_violation_reports_path,
             params: reports_api_payload.to_json,
             headers: { "CONTENT_TYPE" => "application/reports+json" }
      end

      context "when the payload holds several csp-violation reports" do
        let(:reports_api_payload) do
          [
            super().first.deep_merge("body" => { "effectiveDirective" => "script-src-elem" }),
            super().first.deep_merge("body" => { "effectiveDirective" => "style-src-elem" })
          ]
        end

        it "forwards each of them to Sentry in the order received" do
          expect(Sentry).to receive(:capture_message).with("CSP violation: script-src-elem", anything).ordered
          expect(Sentry).to receive(:capture_message).with("CSP violation: style-src-elem", anything).ordered

          post csp_violation_reports_path,
               params: reports_api_payload.to_json,
               headers: { "CONTENT_TYPE" => "application/reports+json" }
        end
      end

      context "when the sourceFile is a browser extension" do
        let(:reports_api_payload) do
          [ super().first.deep_merge("body" => { "blockedURL" => "eval", "sourceFile" => "chrome-extension://xyz/inject.js" }) ]
        end

        it "ignores the report" do
          expect(Sentry).not_to receive(:capture_message)

          post csp_violation_reports_path,
               params: reports_api_payload.to_json,
               headers: { "CONTENT_TYPE" => "application/reports+json" }

          expect(response).to have_http_status(:no_content)
        end
      end

      it "ignores non-csp-violation report types" do
        payload = [ { "type" => "deprecation", "body" => { "id" => "old-api" } } ]
        expect(Sentry).not_to receive(:capture_message)

        post csp_violation_reports_path,
             params: payload.to_json,
             headers: { "CONTENT_TYPE" => "application/reports+json" }

        expect(response).to have_http_status(:no_content)
      end
    end

    context "with malformed JSON body" do
      it "returns 204 without raising" do
        expect(Sentry).not_to receive(:capture_message)

        post csp_violation_reports_path,
             params: "not json{",
             headers: { "CONTENT_TYPE" => "application/csp-report" }

        expect(response).to have_http_status(:no_content)
      end
    end

    context "with invalid byte sequence in body" do
      it "returns 204 without raising" do
        expect(Sentry).not_to receive(:capture_message)

        post csp_violation_reports_path,
             params: "\xFF\xFE".b,
             headers: { "CONTENT_TYPE" => "application/csp-report" }

        expect(response).to have_http_status(:no_content)
      end
    end

    context "with a parseable body of an unexpected shape" do
      {
        "a JSON array as csp-report" => [ "application/csp-report", "[]" ],
        "a JSON number as csp-report" => [ "application/csp-report", "42" ],
        "a JSON string as csp-report" => [ "application/csp-report", '"x"' ],
        "JSON null as csp-report" => [ "application/csp-report", "null" ],
        "a JSON object without a csp-report key" => [ "application/csp-report", "{}" ],
        "an empty csp-report object" => [ "application/csp-report", '{"csp-report":{}}' ],
        "a csp-report key holding a string" => [ "application/csp-report", '{"csp-report":"x"}' ],
        "a csp-report key holding an array" => [ "application/csp-report", '{"csp-report":["x"]}' ],
        "a csp-report key holding a number" => [ "application/csp-report", '{"csp-report":5}' ],
        "a JSON object as reports+json" => [ "application/reports+json", '{"type":"csp-violation","body":{"effectiveDirective":"script-src"}}' ],
        "a JSON number as reports+json" => [ "application/reports+json", "42" ],
        "a JSON string as reports+json" => [ "application/reports+json", '"x"' ],
        "JSON null as reports+json" => [ "application/reports+json", "null" ],
        "a reports+json entry that is not an object" => [ "application/reports+json", '["x", 42, null, ["csp-violation"]]' ],
        "a reports+json body that is a string" => [ "application/reports+json", '[{"type":"csp-violation","body":"x"}]' ],
        "a reports+json body that is an array" => [ "application/reports+json", '[{"type":"csp-violation","body":["x"]}]' ],
        "a reports+json entry without a body" => [ "application/reports+json", '[{"type":"csp-violation"}]' ]
      }.each do |description, (content_type, raw_body)|
        context "with #{description}" do
          it "returns 204 without forwarding anything to Sentry" do
            expect(Sentry).not_to receive(:capture_message)

            post csp_violation_reports_path,
                 params: raw_body,
                 headers: { "CONTENT_TYPE" => content_type }

            expect(response).to have_http_status(:no_content)
          end
        end
      end
    end

    context "with invalid UTF-8 inside a JSON string" do
      {
        "application/csp-report" => "{\"csp-report\":{\"blocked-uri\":\"\xFF://x\"}}",
        "application/reports+json" => "[{\"type\":\"csp-violation\",\"body\":{\"blockedURL\":\"\xFF://x\"}}]"
      }.each do |content_type, raw_body|
        context "when sent as #{content_type}" do
          it "returns 204 without forwarding anything to Sentry" do
            expect(Sentry).not_to receive(:capture_message)

            post csp_violation_reports_path, params: raw_body.b, headers: { "CONTENT_TYPE" => content_type }

            expect(response).to have_http_status(:no_content)
          end
        end
      end
    end

    describe "the directive in the Sentry title" do
      def post_csp_report(report)
        post csp_violation_reports_path,
             params: { "csp-report" => report }.to_json,
             headers: { "CONTENT_TYPE" => "application/csp-report" }
      end

      def post_reports_api(body)
        post csp_violation_reports_path,
             params: [ { "type" => "csp-violation", "body" => body } ].to_json,
             headers: { "CONTENT_TYPE" => "application/reports+json" }
      end

      it "knows exactly the directives Rails' ContentSecurityPolicy builder knows" do
        expect(CspViolationReportsController::KNOWN_DIRECTIVES)
          .to match_array(ActionDispatch::ContentSecurityPolicy.const_get(:DIRECTIVES).values)
      end

      {
        "a known effective directive" => [ "img-src", "script-src", "CSP violation: img-src" ],
        "an unknown effective directive with a known violated one" => [ "made-up-src", "style-src", "CSP violation: style-src" ],
        "a numeric effective directive with a known violated one" => [ 42, "font-src", "CSP violation: font-src" ],
        "unknown directives on both" => [ "made-up-src", "other-src", "CSP violation: unknown" ],
        "an attacker-chosen string" => [ "script-src #{"x" * 50}", nil, "CSP violation: unknown" ],
        "a Hash and an Array" => [ { "a" => "script-src" }, [ "script-src" ], "CSP violation: unknown" ]
      }.each do |description, (effective, violated, title)|
        context "with #{description}" do
          it "titles the csp-report \"#{title}\"" do
            expect(Sentry).to receive(:capture_message).with(title, anything)

            post_csp_report("effective-directive" => effective, "violated-directive" => violated)
          end

          it "titles the reports+json report \"#{title}\"" do
            expect(Sentry).to receive(:capture_message).with(title, anything)

            post_reports_api("effectiveDirective" => effective, "violatedDirective" => violated)
          end
        end
      end
    end

    describe "the extra sent to Sentry" do
      let(:csp_report) do
        {
          "blocked-uri" => "https://evil.example.com/x.js", "column-number" => 3, "disposition" => "enforce",
          "document-uri" => "https://example.com/", "effective-directive" => "script-src-elem", "line-number" => 7,
          "original-policy" => "default-src 'self'", "referrer" => "", "script-sample" => "alert(1)",
          "source-file" => "https://example.com/app.js", "status-code" => 200, "violated-directive" => "script-src-elem"
        }
      end

      let(:reports_api_body) do
        {
          "blockedURL" => "https://evil.example.com/x.js", "columnNumber" => 3, "disposition" => "enforce",
          "documentURL" => "https://example.com/", "effectiveDirective" => "script-src-elem", "lineNumber" => 7,
          "originalPolicy" => "default-src 'self'", "referrer" => "", "sample" => "alert(1)",
          "sourceFile" => "https://example.com/app.js", "statusCode" => 200
        }
      end

      it "keeps only the allow-listed csp-report keys" do
        expect(Sentry).to receive(:capture_message).with(anything, level: :warning, extra: csp_report)

        post csp_violation_reports_path,
             params: { "csp-report" => csp_report.merge("injected" => "x" * 100) }.to_json,
             headers: { "CONTENT_TYPE" => "application/csp-report" }
      end

      it "keeps only the allow-listed reports+json body keys" do
        expect(Sentry).to receive(:capture_message).with(anything, level: :warning, extra: reports_api_body)

        post csp_violation_reports_path,
             params: [ { "type" => "csp-violation", "body" => reports_api_body.merge("injected" => "x" * 100) } ].to_json,
             headers: { "CONTENT_TYPE" => "application/reports+json" }
      end
    end

    context "with a reports+json array mixing junk and one valid entry" do
      let(:raw_body) do
        [ "x", nil, { "type" => "csp-violation", "body" => { "effectiveDirective" => "img-src" } } ].to_json
      end

      it "forwards the valid entry exactly once" do
        expect(Sentry).to receive(:capture_message).with("CSP violation: img-src", anything).once

        post csp_violation_reports_path, params: raw_body, headers: { "CONTENT_TYPE" => "application/reports+json" }
      end
    end

    context "with a blocked URL or source file that is not a string" do
      {
        "a numeric blocked-uri" => [ "application/csp-report", { "csp-report" => { "blocked-uri" => 42 } } ],
        "a Hash blocked-uri" => [ "application/csp-report", { "csp-report" => { "blocked-uri" => { "a" => 1 } } } ],
        "a numeric sourceFile" => [ "application/reports+json", [ { "type" => "csp-violation", "body" => { "sourceFile" => 42 } } ] ],
        "a Hash sourceFile" => [ "application/reports+json", [ { "type" => "csp-violation", "body" => { "sourceFile" => { "a" => 1 } } } ] ]
      }.each do |description, (content_type, payload)|
        context "with #{description}" do
          it "returns 204" do
            post csp_violation_reports_path, params: payload.to_json, headers: { "CONTENT_TYPE" => content_type }

            expect(response).to have_http_status(:no_content)
          end
        end
      end
    end

    describe "the body size cap" do
      let(:limit) { CspViolationReportsController::MAX_BODY_BYTES }
      let(:padding) { limit - { "csp-report" => { "script-sample" => "" } }.to_json.bytesize }
      let(:raw_body) { { "csp-report" => { "script-sample" => "x" * padding } }.to_json }

      it { expect(limit).to eq(64 * 1024) }

      context "when the body is exactly at the cap" do
        it "forwards the report" do
          expect(Sentry).to receive(:capture_message)

          post csp_violation_reports_path, params: raw_body, headers: { "CONTENT_TYPE" => "application/csp-report" }
        end
      end

      context "when the declared length is over the cap" do
        let(:padding) { super() + 1 }

        it "returns 204 without forwarding anything to Sentry" do
          expect(Sentry).not_to receive(:capture_message)

          post csp_violation_reports_path, params: raw_body, headers: { "CONTENT_TYPE" => "application/csp-report" }

          expect(response).to have_http_status(:no_content)
        end
      end

      context "when a small body declares a length over the cap" do
        let(:raw_body) { { "csp-report" => { "effective-directive" => "img-src" } }.to_json }

        it "returns 204 without forwarding anything to Sentry" do
          expect(Sentry).not_to receive(:capture_message)

          post csp_violation_reports_path,
               params: raw_body,
               headers: { "CONTENT_TYPE" => "application/csp-report", "CONTENT_LENGTH" => (limit + 1).to_s }

          expect(response).to have_http_status(:no_content)
        end
      end

      context "when a chunked body is over the cap" do
        let(:padding) { super() + 1 }

        it "returns 204 without forwarding anything to Sentry" do
          expect(Sentry).not_to receive(:capture_message)

          post csp_violation_reports_path,
               params: raw_body,
               headers: { "CONTENT_TYPE" => "application/csp-report", "HTTP_TRANSFER_ENCODING" => "chunked" }

          expect(response).to have_http_status(:no_content)
        end
      end

      context "when a chunked body is at the cap" do
        it "forwards the report" do
          expect(Sentry).to receive(:capture_message)

          post csp_violation_reports_path,
               params: raw_body,
               headers: { "CONTENT_TYPE" => "application/csp-report", "HTTP_TRANSFER_ENCODING" => "chunked" }
        end
      end
    end

    context "with unsupported content type" do
      it "returns 415 Unsupported Media Type" do
        post csp_violation_reports_path,
             params: "{}",
             headers: { "CONTENT_TYPE" => "text/plain" }

        expect(response).to have_http_status(:unsupported_media_type)
      end
    end

    context "without CSRF token" do
      it "does not raise an InvalidAuthenticityToken error" do
        expect {
          post csp_violation_reports_path,
               params: csp_report_payload.to_json,
               headers: { "CONTENT_TYPE" => "application/csp-report" }
        }.not_to raise_error
      end
    end
  end
end
