#!/bin/bash

export AERON_DIR='/dev/shm/aeron-rtc'
export SUB_CONTROL_URI='aeron:ipc'
export SUB_CONTROL_STREAM=2001
export PUB_STATUS_URI='aeron:ipc'
export PUB_STATUS_STREAM=2002
export JULIA_NUM_THREADS=1

# PDU configuration
export PDU_ADDRESS='10.200.0.110'
export PDU_READ_COMMUNITY='public'
export PDU_WRITE_COMMUNITY='private'

cd "$(dirname "$0")"
julia --project=. -e 'using PDUService; PDUService.main()'
