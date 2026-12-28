# smb_connect 0.0.9 (Echo Speak fork)

This is a repository-contained source snapshot of the hosted `smb_connect` 0.0.9 package. The root workspace overrides the hosted package with this path so the SMB signing fix is reproducible in every checkout.

The only behavioral change is in `ServerMessageBlock2.decode`: when the final response's NetBIOS payload is longer than its parsed SMB2 payload, the complete received span is passed to strict signature verification. This covers trailing alignment padding on standalone signed responses while retaining the existing unpadded and compound paths.

The snapshot is based on the pub.dev package locked before the override:

- package: `smb_connect`
- version: `0.0.9`
- hosted SHA-256: `8d82b701f8ff8a736070f6eb5393fe983da1a0f4747a56c3a04bda68765b5e66`
- upstream: https://github.com/vadia/smb_connect
