require 'mini_racer'

class JsExecutor
  class << self
    def extract_urls(code)
      urls = Set.new
      return urls unless code

      context = MiniRacer::Context.new(timeout: 500, max_memory: 20_000_000)
      begin
        context.attach 'greasyforkSetLogger', lambda { |property, value|
          urls << value if URL_SETTERS.include?(property.join('.'))
        }
        context.attach 'greasyforkFunctionLogger', lambda { |property, first_arg|
          urls << first_arg if URL_FUNCTIONS.include?(property.join('.'))
        }

        context.eval(proxy_code)
        context.eval_await("(async function () {\n#{code}\n})()")
      rescue MiniRacer::Error
        # puts code
        # puts e.backtrace.select{|bt| bt.start_with?('JavaScript') }
        # raise e
      ensure
        context.dispose
      end

      urls
    end

    def proxy_code
      js = +<<~JS
        function GreasyforkProxy(reference, initialStringValue) {
          var stringValue = initialStringValue;
          return new Proxy(function() {}, {
            get: function(obj, prop) {
              switch(prop) {
                case 'setTimeout':
                case 'setInterval':
                  return function() { arguments[0](); }
                case 'addEventListener':
                  return function() { arguments[1](new GreasyforkProxy(['(event)'])); }
                case Symbol.toPrimitive:
                  return function(hint) {
                    switch(hint) {
                      case 'number':
                        return 12;
                      case 'string':
                        return typeof stringValue == 'string' ? stringValue : 'twelve';
                      default:
                        return null;
                    }
                  }
              }
              return new GreasyforkProxy(reference.concat(prop));
            },
            set: function(obj, prop, val) {
              var stringVal = val;
              if (typeof val != 'string' && val != null && typeof val[Symbol.toPrimitive] == 'function') {
                try {
                  stringVal = val[Symbol.toPrimitive]('string');
                } catch (e) {}
              }
              if (typeof stringVal == 'string') {
                if (typeof stringValue == 'string') {
                  stringValue = stringVal;
                }
                greasyforkSetLogger(reference.concat(prop), stringVal);
              }
              if (typeof prop == 'string' && prop.startsWith('on') && typeof val == 'function') {
                try {
                  val(new GreasyforkProxy(['(event)']));
                } catch (e) {}
              }
              return true;
            },
            apply: function(target, thisArg, argumentsList) {
              var firstArg = argumentsList[0];
              if (typeof firstArg != 'string' && firstArg != null && typeof firstArg[Symbol.toPrimitive] == 'function') {
                try {
                  firstArg = firstArg[Symbol.toPrimitive]('string');
                } catch (e) {}
              }
              if (typeof firstArg == 'string') {
                greasyforkFunctionLogger(reference, firstArg);
              }
              return new GreasyforkProxy(reference);
            },
            construct: function(target, argumentsList) {
              if (reference.join('.') == 'window.URL' && typeof argumentsList[0] == 'string') {
                return new GreasyforkProxy(reference, argumentsList[0]);
              }
              return new GreasyforkProxy(reference);
            }
          });
        };

        globalThis.window = globalThis;
        globalThis.self = globalThis;
        globalThis.top = globalThis;
        globalThis.parent = globalThis;
      JS

      js << <<~JS
        var locationProxy = GreasyforkProxy(['window', 'location']);
        Object.defineProperty(globalThis, 'location', {
          configurable: true,
          enumerable: true,
          get: function() { return locationProxy; },
          set: function(value) {
            var stringVal = value;
            if (typeof value != 'string' && value != null && typeof value[Symbol.toPrimitive] == 'function') {
              try {
                stringVal = value[Symbol.toPrimitive]('string');
              } catch (e) {}
            }
            if (typeof stringVal == 'string') {
              greasyforkSetLogger(['window', 'location'], stringVal);
            }
          }
        });
      JS

      TOP_LEVEL_MEMBERS.each do |member|
        js << if member.start_with?('on')
                "Object.defineProperty(globalThis, '#{member}', { configurable: true, enumerable: true, get: function() { return GreasyforkProxy(['window', '#{member}']); }, set: function(value) { if (typeof value == 'function') { try { value(new GreasyforkProxy(['(event)'])); } catch (e) {} } } });\n"
              else
                "globalThis.#{member} = GreasyforkProxy(['window']).#{member};\n"
              end
      end

      js
    end
  end

  URL_SETTERS = %w[window.location window.location.href window.document.location window.document.location.href document.location document.location.href].to_set
  URL_FUNCTIONS = %w[window.open window.location.assign window.location.replace window.document.location.assign window.document.location.replace document.location.assign document.location.replace window.GM_openInTab].to_set
  # rubocop:disable-next Metrics/CollectionLiteralLength
  TOP_LEVEL_MEMBERS = %w[
    AbortController AbortSignal Audio AudioContext Blob BroadcastChannel ByteLengthQueuingStrategy
    CanvasRenderingContext2D ClipboardEvent CloseEvent Comment CompositionEvent CustomEvent
    DOMException DOMMatrix DOMParser DOMPoint DOMRect DOMTokenList DataTransfer Document DocumentFragment
    DocumentType DragEvent Element ErrorEvent Event EventSource EventTarget File FileList FileReader FocusEvent
    FontFace FormData HTMLAnchorElement HTMLButtonElement HTMLCanvasElement HTMLCollection HTMLDivElement
    HTMLElement HTMLFormElement HTMLIFrameElement HTMLImageElement HTMLInputElement HTMLMediaElement
    HTMLSelectElement HTMLTextAreaElement HTMLVideoElement Headers History Image ImageData InputEvent
    IntersectionObserver KeyboardEvent Location MessageChannel MessageEvent MessagePort MouseEvent
    MutationObserver MutationRecord Node NodeFilter NodeList Notification Performance PerformanceObserver
    PointerEvent PopStateEvent ProgressEvent Range ReadableStream Request ResizeObserver Response
    Screen Selection ShadowRoot Storage StorageEvent Text TextDecoder TextEncoder TouchEvent URL
    URLSearchParams WebSocket WheelEvent Window Worker WritableStream XMLDocument XMLHttpRequest
    XMLSerializer XPathEvaluator CSS cookieStore navigation reportError scheduler showDirectoryPicker
    showOpenFilePicker showSaveFilePicker structuredClone trustedTypes visualViewport
    close stop focus blur open alert confirm prompt print postMessage captureEvents releaseEvents getSelection
    getComputedStyle matchMedia moveTo moveBy resizeTo resizeBy scroll scrollTo scrollBy requestAnimationFrame
    cancelAnimationFrame getDefaultComputedStyle scrollByLines scrollByPages sizeToContent updateCommands find dump
    setResizable requestIdleCallback cancelIdleCallback btoa atob setTimeout clearTimeout setInterval clearInterval
    queueMicrotask createImageBitmap fetch name history customElements locationbar menubar personalbar scrollbars
    statusbar toolbar status closed event frames length opener frameElement navigator external screen innerWidth
    innerHeight scrollX pageXOffset scrollY pageYOffset screenLeft screenTop screenX screenY outerWidth outerHeight
    performance mozInnerScreenX mozInnerScreenY devicePixelRatio scrollMaxX scrollMaxY fullScreen ondevicemotion
    ondeviceorientation onabsolutedeviceorientation ondeviceproximity onuserproximity ondevicelight InstallTrigger
    sidebar crypto onabort onblur onfocus onauxclick oncanplay oncanplaythrough onchange onclick onclose oncontextmenu
    oncuechange ondblclick ondrag ondragend ondragenter ondragexit ondragleave ondragover ondragstart ondrop
    ondurationchange onemptied onended onformdata oninput oninvalid onkeydown onkeypress onkeyup onload onloadeddata
    onloadedmetadata onloadend onloadstart onmousedown onmouseenter onmouseleave onmousemove onmouseout onmouseover
    onmouseup onwheel onpause onplay onplaying onprogress onratechange onreset onresize onscroll onseeked onseeking
    onselect onshow onstalled onsubmit onsuspend ontimeupdate onvolumechange onwaiting onselectstart ontoggle
    onpointercancel onpointerdown onpointerup onpointermove onpointerout onpointerover onpointerenter onpointerleave
    ongotpointercapture onlostpointercapture onmozfullscreenchange onmozfullscreenerror onanimationcancel onanimationend
    onanimationiteration onanimationstart ontransitioncancel ontransitionend ontransitionrun ontransitionstart
    onwebkitanimationend onwebkitanimationiteration onwebkitanimationstart onwebkittransitionend onerror speechSynthesis
    onafterprint onbeforeprint onbeforeunload onhashchange onlanguagechange onmessage onmessageerror onoffline ononline
    onpagehide onpageshow onpopstate onrejectionhandled onstorage onunhandledrejection onunload localStorage origin
    crossOriginIsolated isSecureContext indexedDB caches sessionStorage document properties addEventListener
    removeEventListener dispatchEvent GM_openInTab
  ].to_set
end
