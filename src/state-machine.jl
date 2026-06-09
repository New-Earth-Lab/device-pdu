# APC PDU Controller via SNMP
# Model: AP7902B (16 outlets)
# SNMP OIDs:
#   Outlet state: 1.3.6.1.4.1.318.1.1.12.3.3.1.1.4.X (1=On, 2=Off)
#   Outlet name:  1.3.6.1.4.1.318.1.1.12.3.3.1.1.2.X

const NUM_OUTLETS = 16
const OID_OUTLET_STATE_BASE = "1.3.6.1.4.1.318.1.1.12.3.3.1.1.4"
const OID_OUTLET_NAME_BASE = "1.3.6.1.4.1.318.1.1.12.3.3.1.1.2"

# SNMP state values
const OUTLET_ON = 1
const OUTLET_OFF = 2

Base.@kwdef mutable struct PDUHSM <: Hsm.AbstractStateMachine
    context::Hsm.StateMachineContext = Hsm.StateMachineContext()

    # Configuration
    address::String = "10.200.0.110"
    read_community::String = "public"
    write_community::String = "private"

    # Outlet states (true=on, false=off)
    outlet_states::Vector{Bool} = fill(false, NUM_OUTLETS)

    # Outlet names
    outlet_names::Vector{String} = fill("", NUM_OUTLETS)
end

function RTCBlock.statevariables(sm::PDUHSM)
    state = (;
        address = sm.address,
        outlet_1 = sm.outlet_states[1],
        outlet_2 = sm.outlet_states[2],
        outlet_3 = sm.outlet_states[3],
        outlet_4 = sm.outlet_states[4],
        outlet_5 = sm.outlet_states[5],
        outlet_6 = sm.outlet_states[6],
        outlet_7 = sm.outlet_states[7],
        outlet_8 = sm.outlet_states[8],
        outlet_9 = sm.outlet_states[9],
        outlet_10 = sm.outlet_states[10],
        outlet_11 = sm.outlet_states[11],
        outlet_12 = sm.outlet_states[12],
        outlet_13 = sm.outlet_states[13],
        outlet_14 = sm.outlet_states[14],
        outlet_15 = sm.outlet_states[15],
        outlet_16 = sm.outlet_states[16],
    )
    return state
end

const sm = PDUHSM()

include("generic-device-state-machine.jl")

# SNMP helper functions
function snmp_get(address::String, community::String, oid::String)::Union{Int, Nothing}
    try
        result = read(`snmpget -v2c -c $community -Oqv $address $oid`, String)
        return parse(Int, strip(result))
    catch e
        @error "SNMP GET failed" oid=oid exception=(e, catch_backtrace())
        return nothing
    end
end

function snmp_set(address::String, community::String, oid::String, value::Int)::Bool
    try
        run(`snmpset -v2c -c $community $address $oid i $value`)
        return true
    catch e
        @error "SNMP SET failed" oid=oid value=value exception=(e, catch_backtrace())
        return false
    end
end

function get_outlet_state(sm::PDUHSM, outlet::Int)::Union{Bool, Nothing}
    if outlet < 1 || outlet > NUM_OUTLETS
        @error "Invalid outlet number" outlet=outlet
        return nothing
    end
    oid = "$(OID_OUTLET_STATE_BASE).$(outlet)"
    result = snmp_get(sm.address, sm.read_community, oid)
    if result === nothing
        return nothing
    end
    return result == OUTLET_ON
end

function set_outlet_state(sm::PDUHSM, outlet::Int, state::Bool)::Bool
    if outlet < 1 || outlet > NUM_OUTLETS
        @error "Invalid outlet number" outlet=outlet
        return false
    end
    oid = "$(OID_OUTLET_STATE_BASE).$(outlet)"
    value = state ? OUTLET_ON : OUTLET_OFF
    success = snmp_set(sm.address, sm.write_community, oid, value)
    if success
        sm.outlet_states[outlet] = state
        @info "Set outlet $outlet to $(state ? "ON" : "OFF")"
    end
    return success
end

function poll_all_outlet_states(sm::PDUHSM)
    for i in 1:NUM_OUTLETS
        state = get_outlet_state(sm, i)
        if state !== nothing
            sm.outlet_states[i] = state
        end
    end
end

function get_outlet_name(sm::PDUHSM, outlet::Int)::Union{String, Nothing}
    if outlet < 1 || outlet > NUM_OUTLETS
        return nothing
    end
    oid = "$(OID_OUTLET_NAME_BASE).$(outlet)"
    try
        result = read(`snmpget -v2c -c $(sm.read_community) -Oqv $(sm.address) $oid`, String)
        return strip(result, ['"', ' ', '\n'])
    catch e
        @error "Failed to get outlet name" outlet=outlet exception=(e, catch_backtrace())
        return nothing
    end
end

function poll_outlet_names(sm::PDUHSM)
    for i in 1:NUM_OUTLETS
        name = get_outlet_name(sm, i)
        if name !== nothing
            sm.outlet_names[i] = name
        end
    end
end

# Property setters
Hsm.on_event!(sm, :Top, :address) do payload
    event_info = EventMessage(payload, initialize=false)
    sm.address = getargument(String, event_info)
    return Hsm.Handled
end

Hsm.on_event!(sm, :Top, :read_community) do payload
    event_info = EventMessage(payload, initialize=false)
    sm.read_community = getargument(String, event_info)
    return Hsm.Handled
end

Hsm.on_event!(sm, :Top, :write_community) do payload
    event_info = EventMessage(payload, initialize=false)
    sm.write_community = getargument(String, event_info)
    return Hsm.Handled
end

# On entering Connected state, initialize from environment and poll outlet states
Hsm.on_initial!(sm, :Connected) do
    if haskey(ENV, "PDU_ADDRESS")
        sm.address = ENV["PDU_ADDRESS"]
    end
    if haskey(ENV, "PDU_READ_COMMUNITY")
        sm.read_community = ENV["PDU_READ_COMMUNITY"]
    end
    if haskey(ENV, "PDU_WRITE_COMMUNITY")
        sm.write_community = ENV["PDU_WRITE_COMMUNITY"]
    end

    @info "PDU controller ready at $(sm.address)"
    poll_all_outlet_states(sm)
    poll_outlet_names(sm)
    push!(event_queue, :StatusRequest)
    return
end

# Generate outlet control handlers for each outlet (1-16)
for i in 1:NUM_OUTLETS
    outlet_event = Symbol("outlet_$i")

    @eval Hsm.on_event!(sm, :Connected, $(QuoteNode(outlet_event))) do payload
        event_info = EventMessage(payload, initialize=false)
        state_value = getargument(Float64, event_info)
        state = state_value > 0.5
        set_outlet_state(sm, $i, state)
        return Hsm.Handled
    end
end

Hsm.on_exit!(sm, :Connected) do
    @info "Disconnecting from PDU"
    return
end
