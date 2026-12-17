# Preserve host references across rollback

Status: Implemented

A V host may keep a reference to a cart while a script updates its entries. Reconstructing the cart through JSON would sever references and lose cycles.

Represent each object, array or closure as a shared cell. A [[data:Checkpoint]] stores copies of bindings, field maps, array items, the random generator state and remaining guest budget. Restore by writing back into the same cells. The checkpoint is local to its originating session. Retained snapshots cost host memory proportional to reachable state.

The checkout example reserves two units, restores its quote and reserves three units. The host's original receipt array must show only the last order. A checkpoint from another session must fail. Host callbacks with external side effects must be handled separately by the application.
