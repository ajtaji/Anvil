; SPDX-License-Identifier: MIT
; The words of a file transfer over the network console's port: Anvil/Core/netconsole.pbi, A FILE'S BYTES ARE NEVER TYPING.
; Here because a board may include the receiver (xfer.pbi) before the console.
#NETCON_XFER_HEAD  = 12
#NETCON_XFER_END   = $FFFFFFFF
#NETCON_XFER_GIVEN_UP = $FFFFFFFE
#NETCON_XFER_OK    = $F0F0F0F0
#NETCON_XFER_BAD   = $E1E1E1E1
