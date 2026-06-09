module PDUService
using Hsm
using Aeron
using RTCBlock
using StaticStrings
using SpidersMessageEncoding

aeron_ctx::AeronContext = AeronContext()
const event_queue::Channel{Symbol} = Channel{Symbol}(10)
const last_poll = Ref(time())

include("state-machine.jl")

function main(ARGS=[])
    global aeron_ctx = AeronContext()

    poll_callback = function()
        # Poll PDU outlet states periodically
        poll_all_outlet_states(sm)
        return
    end

    RTCBlock.serve(sm, event_queue, aeron=aeron_ctx) do
        if time() - last_poll[] > 4.0  # Poll every 4 seconds
            poll_callback()
            push!(event_queue, :StatusRequest)
            last_poll[] = time()
        else
            sleep(0.01)
        end
    end
end

end
