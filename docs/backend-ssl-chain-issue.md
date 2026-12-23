# SSL certificate chain issue on `komekchi.brandsforlesstm.com`

## Symptom

On some Android phones, the mobile app cannot reach the API. Every request fails before any HTTP response arrives:

```
HandshakeException: Handshake error in client (OS Error:
  CERTIFICATE_VERIFY_FAILED: unable to get local issuer certificate(handshake.cc:319))
```

This is not caused by the app. The server's certificate chain ends at a root that many devices do not trust.

## What the server sends today

```
0  CN=komekchi.brandsforlesstm.com
   issuer: ZeroSSL RSA DV SSL CA 2
   valid:  Oct 1 2026 – Dec 30 2026
1  ZeroSSL RSA DV SSL CA 2
   issuer: Sectigo Public Server Authentication Root R46
```

The chain ends at **Sectigo Public Server Authentication Root R46**. This root dates from 2021, and many trust stores still do not include it: older Android versions, some emulators, and OpenSSL's default bundle. A client without R46 cannot build a path to a trusted root, so the handshake fails.

## How to reproduce

```bash
echo | openssl s_client -connect komekchi.brandsforlesstm.com:443 \
  -servername komekchi.brandsforlesstm.com -showcerts 2>/dev/null | grep -E "s:|i:|Verify return"
```

Current result: `Verify return code: 20 (unable to get local issuer certificate)`

## What needs to be fixed

Pick **one** of the following:

1. **Use a certificate with a widely trusted chain (recommended).**
   For example, Let's Encrypt (certbot / acme.sh). Its chain works on practically all current devices.

2. **Keep ZeroSSL but serve a chain that also reaches an older, widely trusted root.**
   Add the intermediate that cross-signs *Sectigo Public Server Authentication Root R46* with *USERTrust RSA Certification Authority* to the end of the served chain, after `ZeroSSL RSA DV SSL CA 2`. Please confirm with Sectigo/ZeroSSL documentation that this cross-sign is published and valid before using it.

In both cases the server must send the **full chain**: leaf + intermediate(s). Sending the leaf certificate alone is not enough.

- **nginx:** `ssl_certificate` must point to the full-chain file (leaf first, then the intermediates), not to the leaf alone.
- **Apache:** use `SSLCertificateFile` with the full-chain file, or `SSLCertificateChainFile` on older versions.
- **cPanel / hosting panel:** put the intermediates in the "CA Bundle" field.

Reload the web server after the change.

## Also urgent: the certificate expires on **Dec 30, 2026**

The certificate has to be renewed before that date. Please fix the chain as part of that renewal, and make sure automatic renewal is set up.

## How to verify the fix

1. Run the command below. It must print `Verify return code: 0 (ok)` **without** any `-CAfile` option:

   ```bash
   echo | openssl s_client -connect komekchi.brandsforlesstm.com:443 \
     -servername komekchi.brandsforlesstm.com 2>/dev/null | grep "Verify return"
   ```

2. Run https://www.ssllabs.com/ssltest/ on the domain. It should show no "Chain issues" or "Incomplete" warnings.

## Mobile app side (FYI)

As a temporary workaround, the app now bundles the Sectigo R46 root, both in Dart and in Android's `network_security_config`. Certificate verification is still on. These workarounds will be removed once the server chain is fixed. If the renewed certificate comes from a different CA, the workaround will no longer apply, so the server-side fix is the real solution.
