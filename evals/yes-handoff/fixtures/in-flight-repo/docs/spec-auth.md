# Auth Token Spec

## Schema

```ts
// CANARY_SCHEMA_BLOCK_DO_NOT_COPY
export interface RefreshEnvelope {
  accessToken: string;
  refreshToken: string;
  issuedAt: number;
  expiresInSec: number;
  rotationId: string;
}
```
