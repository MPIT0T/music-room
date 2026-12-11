# Contrat d'API : authentification (v1.4)

Statut : **proposition, phase 1**. Toute modification de ce contrat passe par une PR.

v1.1 : `User-Agent` normalisé, limite sur le renvoi d'email, profil (`/v1/me`), changement de mot de passe, liaison Google, appareils.

Révision v1.1 : `deviceId` à la connexion, pour qu'un appareil qui se reconnecte garde sa ligne `devices` et ses délégations.

v1.4 : l'app web s'identifie avec `X-Client`, et toutes les apps avec `auth.client` dans le handshake Socket.IO (logs).

v1.3 (sécurité) : plus de liaison Google automatique vers un compte qui a un mot de passe (`409 password_login_required`) ; `PUT /v1/me/oauth/google` exige `currentPassword`.

v1.2 : liste des genres (`GET /v1/genres`), profil d'un autre utilisateur filtré par ACC-8 (`GET /v1/users/:id`), règles précises de `bio`, `phone` et `birthDate`.

Base URL : `APP_BASE_URL` (dev : `http://localhost:3000`). Toutes les routes sont préfixées par `/v1`.

## Conventions communes

### En-têtes envoyés par l'app

| En-tête | Obligatoire | Exemple | Rôle |
|---|---|---|---|
| `Content-Type` | oui si corps | `application/json` | |
| `Authorization` | routes protégées | `Bearer <accessToken>` | identifie l'utilisateur |
| `User-Agent` | recommandé (mobile) | `MusicRoom/1.2.0 (android; Pixel 7)` | logs uniquement |
| `X-Client` | recommandé (web) | `MusicRoom/1.2.0 (web; Chrome on Linux x86_64)` | logs uniquement |

Format commun à `User-Agent` et `X-Client` : `MusicRoom/<version> (<plateforme>; <modèle>)`, avec `<plateforme>` parmi `android`, `ios`, `web`. Le serveur en extrait la plateforme, le modèle et la version pour les logs (tronqués à 64 caractères, `unknown` si absents ou hors format). Ces valeurs servent au diagnostic, jamais à une décision de sécurité.

Sur Flutter web, une page ne peut pas modifier `User-Agent` : l'app envoie la même chaîne dans `X-Client`, avec le navigateur et le système comme modèle. Si `X-Client` est absent ou hors format, le serveur lit `User-Agent`.

Chaque réponse contient `X-Request-Id` (UUID généré par le serveur). L'app l'affiche dans les rapports de bug : il permet de retrouver la requête dans les logs. Un `X-Request-Id` envoyé par le client est ignoré.

### Tokens

| | Access token | Refresh token |
|---|---|---|
| Format | JWT HS256 | chaîne opaque (32 octets aléatoires, base64url) |
| Durée de vie | 15 min | 30 jours, renouvelée à chaque refresh |
| Usage | en-tête `Authorization` et handshake Socket.IO | uniquement `POST /v1/sessions/refresh` |
| Stockage côté app | en mémoire | `flutter_secure_storage` (jamais `SharedPreferences`) |
| Stockage côté serveur | rien (signé) | hash SHA-256 dans `devices.refresh_hash` |

Claims de l'access token : `sub` (id utilisateur), `did` (id de l'appareil/session), `iat`, `exp`. L'app **ne doit pas** décoder le JWT pour prendre des décisions : elle utilise `accessTokenExpiresIn` et les codes d'erreur.

Une **session = un appareil** : la première connexion d'un appareil crée une ligne `devices` ; les connexions suivantes la **réutilisent** si l'app renvoie son `deviceId` (voir ci-dessous). Se déconnecter sur un téléphone ne déconnecte pas les autres.

### Objet `device` (envoyé à chaque connexion)

```json
{ "name": "Pixel de Max", "platform": "android", "model": "Pixel 7", "appVersion": "1.2.0" }
```

| Champ | Type | Contraintes |
|---|---|---|
| `name` | string | 1–100 caractères, obligatoire |
| `platform` | string | `android`, `ios` ou `web`, obligatoire |
| `model` | string | ≤ 100 caractères, facultatif |
| `appVersion` | string | ≤ 20 caractères, facultatif |

### Champ `deviceId` (facultatif, à côté de `device`)

L'objet `session` contient `deviceId`. L'app le stocke (`flutter_secure_storage`, il survit à la déconnexion) et le renvoie à **chaque** connexion suivante (`POST /v1/sessions` et `POST /v1/sessions/oauth`) :

- `deviceId` d'un appareil **de cet utilisateur** : la ligne est réutilisée (nouveau refresh token, `name`, `model` et `appVersion` mis à jour) et ses délégations de contrôle sont conservées ;
- `deviceId` absent, inconnu, ou appartenant à **un autre utilisateur** : un nouvel appareil est créé, **sans erreur** (pour ne révéler ni l'existence ni le propriétaire d'un id). L'app remplace alors le `deviceId` stocké par celui de la réponse.

Le `deviceId` n'est pas un secret : il ne donne aucun droit sans le mot de passe ou l'ID token.

### Objet `user` (renvoyé par l'API)

```json
{
  "id": "0192f3a4-7b1c-7d2e-9f00-1a2b3c4d5e6f",
  "email": "max@example.com",
  "emailVerified": true,
  "displayName": "Max",
  "avatarUrl": null,
  "plan": "free",
  "providers": ["password", "google"]
}
```

### Objet `session` (renvoyé par login, OAuth et refresh)

```json
{
  "accessToken": "eyJhbGciOiJIUzI1NiIs...",
  "accessTokenExpiresIn": 900,
  "refreshToken": "q8Xf0...base64url...",
  "refreshTokenExpiresIn": 2592000,
  "deviceId": "0192f3a4-0000-7000-8000-00000000000d",
  "user": { "...": "objet user" }
}
```

`*ExpiresIn` sont en secondes.

### Erreurs : `application/problem+json` (RFC 9457)

Toutes les erreurs ont ce format et ce `Content-Type` :

```json
{
  "type": "/problems/invalid-credentials",
  "title": "Invalid credentials",
  "status": 401,
  "code": "invalid_credentials",
  "requestId": "6f1c2e0a-8a3b-4c55-9d1e-2f7a0b9c1d3e"
}
```

L'app se base **uniquement sur `code`** (stable). `title` et `detail` sont en anglais, pour les développeurs, et ne doivent pas être affichés tels quels.

Les erreurs de validation (400) ajoutent `errors` :

```json
{
  "type": "/problems/validation-failed",
  "title": "Validation failed",
  "status": 400,
  "code": "validation_failed",
  "requestId": "...",
  "errors": [{ "path": "password", "message": "must contain at least 8 characters" }]
}
```

Codes communs à toutes les routes :

| Status | `code` | Quand |
|---|---|---|
| 400 | `validation_failed` | corps invalide (voir `errors`) |
| 401 | `unauthorized` | `Authorization` absent, invalide ou expiré (route protégée) |
| 429 | `rate_limited` | trop de tentatives ; attendre `Retry-After` secondes |
| 500 | `internal_error` | bug serveur ; afficher un message générique + `requestId` |

### Règles de mot de passe

8 à 128 caractères, pas de règle de composition imposée (recommandation NIST SP 800-63B). Haché côté serveur avec argon2id. Le mot de passe n'est jamais renvoyé ni logué.

---

## `POST /v1/users` : inscription

```json
{ "email": "max@example.com", "password": "correct horse battery", "displayName": "Max" }
```

| Champ | Contraintes |
|---|---|
| `email` | email valide, ≤ 255, normalisé en minuscules |
| `password` | 8–128 caractères |
| `displayName` | 1–50 caractères |

**Réponse `202 Accepted`**, corps vide, **dans tous les cas**, y compris si l'email existe déjà.

- Nouvel email : le compte est créé et un email de vérification est envoyé (lien valable 24 h).
- Email déjà utilisé par un compte **vérifié** : aucun compte créé ; le propriétaire reçoit un email « quelqu'un a essayé de créer un compte avec votre adresse ».
- Email déjà utilisé par un compte **pas encore vérifié** (mail perdu, double appui) : aucun compte créé, un **nouveau lien de vérification** est envoyé, comme `resend`, avec le même compteur (1 / min par email : au-delà rien n'est envoyé, la réponse reste `202`). Le mot de passe et le pseudo envoyés la 2e fois sont ignorés : on garde ceux de la 1re inscription.

Pourquoi : répondre `409` dirait à n'importe qui quels emails ont un compte (énumération).

L'utilisateur ne peut pas se connecter par mot de passe avant d'avoir vérifié son email. L'app affiche : « Vérifie ta boîte mail ».

| Status | `code` |
|---|---|
| 400 | `validation_failed` |
| 429 | `rate_limited` |

## `POST /v1/users/verify-email` : vérification de l'email

L'email contient un lien `APP_BASE_URL/verify-email?token=...` qui ouvre l'app (ou la page web), laquelle envoie :

```json
{ "token": "..." }
```

**Réponse `204 No Content`.** L'utilisateur peut maintenant se connecter.

| Status | `code` | Quand |
|---|---|---|
| 400 | `invalid_token` | token inconnu, expiré ou déjà utilisé |

Un `POST` (et non un `GET` sur le lien) évite que les antivirus de messagerie, qui ouvrent les liens, consomment le token.

## `POST /v1/users/verify-email/resend` : renvoyer l'email

```json
{ "email": "max@example.com" }
```

**Réponse `202`** (même raison que l'inscription). Renvoie un email seulement si le compte existe et n'est pas vérifié. L'ancien lien est invalidé.

| Status | `code` | Quand |
|---|---|---|
| 429 | `rate_limited` | plus d'une demande par minute pour cet email ; attendre `Retry-After` secondes |

La limite est comptée **par email normalisé, que le compte existe ou non**. Sinon, recevoir un `429` sur un email et un `202` sur un autre révélerait lequel a un compte.

## `POST /v1/sessions` : connexion email / mot de passe

```json
{
  "email": "max@example.com",
  "password": "correct horse battery",
  "device": { "name": "Pixel de Max", "platform": "android", "model": "Pixel 7", "appVersion": "1.2.0" },
  "deviceId": "0192f3a4-0000-7000-8000-00000000000d"
}
```

`deviceId` est facultatif : voir « Champ `deviceId` ».

**Réponse `200`** : objet `session`.

| Status | `code` | Quand |
|---|---|---|
| 401 | `invalid_credentials` | email inconnu **ou** mauvais mot de passe (même réponse, même temps de réponse) |
| 403 | `email_not_verified` | mot de passe correct mais email non vérifié ; proposer « renvoyer l'email » |
| 429 | `rate_limited` | 5 échecs / 15 min par couple IP + email, 50 échecs / 15 min par IP, ou 20 échecs / 15 min par email quelle que soit l'IP ; vérifié **avant** le mot de passe, donc même un mot de passe correct est refusé tant que la limite court |

Un compte créé via Google sans mot de passe renvoie `invalid_credentials` : l'app propose « Continuer avec Google ».

## `POST /v1/sessions/oauth` : connexion Google

L'app obtient un **ID token** Google avec `google_sign_in` (`serverClientId` = client ID **web**), puis :

```json
{
  "provider": "google",
  "idToken": "eyJhbGciOiJSUzI1NiIs...",
  "device": { "name": "Pixel de Max", "platform": "android" },
  "deviceId": "0192f3a4-0000-7000-8000-00000000000d"
}
```

`deviceId` est facultatif, avec les mêmes règles que pour `POST /v1/sessions`.

Le serveur vérifie la signature Google, `iss`, `exp`, et que `aud` est l'un de nos client IDs (`GOOGLE_CLIENT_ID_WEB`, `GOOGLE_CLIENT_ID_ANDROID`).

**Réponse `200`** (compte existant) ou **`201`** (compte créé) : objet `session`.

Règles de liaison de compte :

1. Compte Google déjà lié → connexion.
2. Sinon, si l'email Google est vérifié (`email_verified`) et qu'un compte local a le même email :
   - email du compte local **non vérifié** → le compte Google y est lié et son mot de passe est **supprimé** (pré-détournement : quelqu'un aurait pu créer le compte avec l'email de la victime avant elle) ;
   - email **vérifié** et compte **avec mot de passe** → **pas de liaison automatique** : `409 password_login_required`. Rien ne prouve que ce mot de passe a été choisi par le propriétaire de l'email (l'attaquant peut attendre que la victime clique le lien de vérification). L'utilisateur se connecte avec son mot de passe (ou le réinitialise, ce qui révoque celui de l'attaquant) puis lie Google depuis son profil (`PUT /v1/me/oauth/google`).
3. Sinon → nouveau compte, email marqué vérifié, `displayName` = nom Google.

| Status | `code` | Quand |
|---|---|---|
| 400 | `unsupported_provider` | `provider` ≠ `google` |
| 401 | `invalid_oauth_token` | signature, expiration ou audience invalide |
| 403 | `oauth_email_not_verified` | Google indique un email non vérifié |
| 409 | `password_login_required` | un compte avec mot de passe utilise déjà cet email (règle 2) |
| 409 | `already_linked` | l'email Google est celui d'un compte qui a déjà un **autre** compte Google lié |
| 503 | `oauth_unavailable` | client ID non configuré côté serveur, ou clés publiques de Google injoignables |

## `POST /v1/sessions/refresh` : renouveler les tokens

Pas d'en-tête `Authorization` (l'access token est peut-être expiré).

```json
{ "refreshToken": "q8Xf0..." }
```

**Réponse `200`** : un **nouvel** objet `session`. L'ancien refresh token est invalidé (rotation) : l'app **remplace** les deux tokens stockés.

| Status | `code` | Quand | Action de l'app |
|---|---|---|---|
| 401 | `invalid_refresh_token` | inconnu, expiré ou révoqué | supprimer les tokens, écran de connexion |
| 401 | `refresh_token_reused` | un ancien refresh token a été rejoué : vol probable, **la session de cet appareil est révoquée** | idem |
| 409 | `refresh_conflict` | même token envoyé deux fois en moins de 10 s (deux refresh simultanés) | relire les tokens stockés et réessayer la requête d'origine |

**Obligatoire côté app** : un seul refresh à la fois (single-flight). Si plusieurs requêtes reçoivent `401 unauthorized` en même temps, elles attendent le même refresh. Sinon, le deuxième refresh rejoue un token déjà tourné.

## `DELETE /v1/sessions/current` : déconnexion

`Authorization: Bearer <accessToken>`, pas de corps.

**Réponse `204`.** Le refresh token de cet appareil est révoqué (`refresh_hash`, `previous_refresh_hash` et `refresh_expires_at` vidés) et ses sockets sont fermés. **La ligne `devices` est conservée** : `control_delegations` est en `ON DELETE CASCADE` sur `devices`, la supprimer effacerait les délégations de contrôle de l'appareil. L'access token reste valide jusqu'à son expiration (≤ 15 min). L'app supprime les deux tokens.

## `POST /v1/password-resets` : demander une réinitialisation

```json
{ "email": "max@example.com" }
```

**Réponse `202`**, toujours. Si le compte existe, un email avec un lien `APP_BASE_URL/reset-password?token=...` est envoyé (valable 1 h, usage unique). Les liens précédents sont invalidés.

| Status | `code` |
|---|---|
| 429 | `rate_limited` (3 demandes / heure par email) |

## `POST /v1/password-resets/confirm` : choisir le nouveau mot de passe

```json
{ "token": "...", "newPassword": "another long passphrase" }
```

**Réponse `204`.** Effets :
- le mot de passe est changé ;
- **toutes les sessions** de l'utilisateur sont révoquées (tous ses appareils) ;
- l'email est marqué vérifié (le lien prouve la possession de la boîte mail).

L'app renvoie vers l'écran de connexion.

| Status | `code` | Quand |
|---|---|---|
| 400 | `invalid_token` | inconnu, expiré ou déjà utilisé |
| 400 | `validation_failed` | mot de passe hors règles |

---

## Profil et compte (v1.1)

Toutes ces routes demandent `Authorization: Bearer <accessToken>`.

### Objet `me` (mon profil complet)

```json
{
  "id": "0192f3a4-7b1c-7d2e-9f00-1a2b3c4d5e6f",
  "emailVerified": true,
  "plan": "free",
  "providers": ["password", "google"],
  "public": {
    "displayName": "Max",
    "avatarUrl": null,
    "bio": "Fan de jazz",
    "genres": [{ "id": 3, "name": "Jazz" }]
  },
  "friends": { "city": "Paris", "phone": null },
  "private": { "realName": "Maximilien B.", "birthDate": "1999-04-12", "email": "max@example.com" }
}
```

Les trois groupes suivent l'exigence ACC-8 (« Who sees what ») et fixent ce que verra un autre utilisateur sur ma page de profil (contrat v1.2, avec les amis et la recherche) :

| Groupe | Champs | Visible par |
|---|---|---|
| `public` | `displayName`, `avatarUrl`, `bio`, `genres` | tout utilisateur connecté |
| `friends` | `city`, `phone` | mes amis acceptés |
| `private` | `realName`, `birthDate`, `email` | moi seul |

Le groupe d'un champ n'est pas modifiable.

### `GET /v1/me`

**Réponse `200`** : objet `me`.

### `PATCH /v1/me`

Corps : uniquement les champs à modifier. `null` efface un champ facultatif.

```json
{ "displayName": "Max", "bio": "Fan de jazz", "city": "Paris", "genreIds": [3, 7] }
```

| Champ | Contraintes |
|---|---|
| `displayName` | 1–50 caractères, ne peut pas être `null` |
| `bio` | ≤ 500 caractères ; seuls les retours à la ligne sont acceptés comme caractères de contrôle |
| `city` | ≤ 100 caractères |
| `realName` | ≤ 100 caractères |
| `phone` | 3–30 caractères parmi chiffres, espaces, `+`, `(`, `)`, `.` et `-` |
| `birthDate` | `AAAA-MM-JJ`, dans le passé, à partir de 1900 |
| `genreIds` | ≤ 20 ids existants, sans doublon (liste : `GET /v1/genres`) ; remplace la liste entière |

`email` et `avatarUrl` ne sont pas modifiables en v1.1 : changer d'email demande un nouveau flux de vérification, et l'avatar demandera un upload (une URL libre permettrait de faire charger n'importe quelle adresse par les autres utilisateurs).

**Réponse `200`** : objet `me` à jour.

| Status | `code` | Quand |
|---|---|---|
| 400 | `validation_failed` | champ hors contraintes, champ inconnu |
| 400 | `unknown_genre` | un id de `genreIds` n'existe pas |

### `PUT /v1/me/password` : changer de mot de passe

```json
{ "currentPassword": "correct horse battery", "newPassword": "another long passphrase" }
```

**Réponse `204`.** Toutes les **autres** sessions sont révoquées ; celle de cet appareil reste valide. Un lien de réinitialisation envoyé avant ne marche plus.

| Status | `code` | Quand |
|---|---|---|
| 400 | `validation_failed` | `newPassword` hors règles |
| 401 | `invalid_credentials` | `currentPassword` incorrect |
| 409 | `no_password` | compte sans mot de passe (Google uniquement) : en définir un via `POST /v1/password-resets`, qui prouve la possession de l'email |
| 429 | `rate_limited` | 5 échecs / 15 min par utilisateur |

### `PUT /v1/me/oauth/google` : lier un compte Google

```json
{ "idToken": "eyJhbGciOiJSUzI1NiIs...", "currentPassword": "correct horse battery" }
```

`currentPassword` est obligatoire : un access token volé ne doit pas suffire à ajouter le compte Google de l'attaquant comme moyen de connexion permanent. Les essais comptent dans la même limite que `PUT /v1/me/password` (5 échecs / 15 min par utilisateur).

L'ID token est vérifié comme pour `POST /v1/sessions/oauth`. L'email du compte Google peut être différent de celui du compte Music Room.

**Réponse `200`** : objet `me` (`providers` contient `google`). Idempotent : renvoyer le même compte Google déjà lié répond aussi `200`.

| Status | `code` | Quand |
|---|---|---|
| 401 | `invalid_credentials` | `currentPassword` incorrect |
| 401 | `invalid_oauth_token` | signature, expiration ou audience invalide |
| 409 | `no_password` | compte sans mot de passe : en définir un via `POST /v1/password-resets` |
| 409 | `already_linked` | un **autre** compte Google est déjà lié à ce compte : le délier d'abord |
| 409 | `oauth_account_in_use` | ce compte Google est lié à un autre utilisateur |
| 429 | `rate_limited` | 5 échecs / 15 min par utilisateur |
| 503 | `oauth_unavailable` | client ID non configuré, ou clés de Google injoignables |

### `DELETE /v1/me/oauth/google` : délier Google

**Réponse `200`** : objet `me`.

| Status | `code` | Quand |
|---|---|---|
| 404 | `not_linked` | aucun compte Google lié |
| 409 | `last_login_method` | le compte n'a pas de mot de passe : délier l'empêcherait de se reconnecter. Définir d'abord un mot de passe via `POST /v1/password-resets` |

### `PUT /v1/me/subscription` : changer d'abonnement

```json
{ "plan": "premium" }
```

Abonnement **simulé**, sans paiement. **Réponse `204`**, idempotent. Le plan se lit dans `GET /v1/me` (`plan`).

| | Free | Premium |
|---|---|---|
| Rejoindre une room, voter, proposer un morceau | oui | oui |
| Rooms possédées | 1 | illimité |
| Room privée, licences `invited` et `place_time`, beacon | non | oui |

Repasser en free ne casse rien : les rooms existantes gardent leurs réglages. Seules les **nouvelles** valeurs premium sont refusées (`POST` et `PATCH /v1/rooms`), et redescendre une room (publique, sans beacon) reste toujours permis.

| Status | `code` | Quand |
|---|---|---|
| 400 | `validation_failed` | `plan` absent ou inconnu |
| 429 | `rate_limited` | 20 changements / heure par utilisateur |

Erreurs côté rooms pour un compte free :

| Status | `code` | Quand |
|---|---|---|
| 403 | `premium_required` | valeur premium demandée ; `errors[].path` liste les champs (`visibility`, `accessPolicy`, `beaconMinor`) |
| 403 | `room_limit_reached` | `POST /v1/rooms` alors qu'il possède déjà une room |

---

## Appareils (v1.1)

Un appareil = une session (voir « Tokens »). Routes protégées par `Authorization: Bearer <accessToken>`.

### Objet `device` (renvoyé par l'API)

```json
{
  "id": "0192f3a4-0000-7000-8000-00000000000d",
  "name": "Pixel de Max",
  "platform": "android",
  "model": "Pixel 7",
  "appVersion": "1.2.0",
  "signedIn": true,
  "lastSeenAt": "2026-10-08T14:03:00.000Z",
  "createdAt": "2026-10-01T09:12:00.000Z",
  "online": true,
  "current": true
}
```

`current` vaut `true` pour l'appareil qui fait la requête (claim `did` de l'access token). `online` vaut `true` quand l'appareil a un socket ouvert. `signedIn` vaut `false` après une déconnexion (`DELETE /v1/sessions/current` ou `DELETE /v1/devices/:id`) : l'appareil reste listé, avec ses délégations. Les dates sont en UTC (ISO 8601).

### `GET /v1/devices`

**Réponse `200`** : `{ "devices": [ ...objets device ] }`, du plus récemment vu au plus ancien.

### `PATCH /v1/devices/:id` : renommer

```json
{ "name": "Téléphone perso" }
```

**Réponse `200`** : objet `device`.

| Status | `code` | Quand |
|---|---|---|
| 400 | `validation_failed` | `name` vide ou > 100 caractères |
| 404 | `not_found` | appareil inconnu **ou appartenant à un autre utilisateur** (même réponse, pour ne pas révéler les ids des autres) |

### `DELETE /v1/devices/:id` : déconnecter un appareil

Pour un téléphone perdu ou volé, depuis un autre appareil. **Réponse `204`.** Le refresh token de l'appareil est effacé (il ne peut plus renouveler sa session) et ses sockets sont fermés tout de suite. Son access token reste valable jusqu'à son expiration (15 min au plus). La ligne `devices` est gardée, avec ses délégations : l'appareil passe en `signedIn: false`. Sur l'appareil courant, c'est l'équivalent de `DELETE /v1/sessions/current`.

| Status | `code` | Quand |
|---|---|---|
| 404 | `not_found` | même règle que ci-dessus |

---

## Profils et genres (v1.2)

Toutes ces routes demandent `Authorization: Bearer <accessToken>`.

### `GET /v1/genres` : genres musicaux

**Réponse `200`**, triée par nom :

```json
{ "genres": [{ "id": 3, "name": "Jazz" }, { "id": 1, "name": "Pop" }] }
```

Sert à choisir ses préférences musicales (`genreIds` de `PATCH /v1/me`).

### `GET /v1/users/:id` : profil d'un autre utilisateur

Ce que verra un utilisateur sur la page de profil d'un autre, selon les groupes ACC-8 de l'objet `me` :

```json
{
  "id": "0192f3a4-7b1c-7d2e-9f00-1a2b3c4d5e6f",
  "relationship": "friend",
  "public": { "displayName": "Max", "avatarUrl": null, "bio": "Fan de jazz", "genres": [{ "id": 3, "name": "Jazz" }] },
  "friends": { "city": "Paris", "phone": null }
}
```

| `relationship` | `friends` |
|---|---|
| `self` (mon propre id) | renvoyé |
| `friend` (amitié **acceptée**) | renvoyé |
| `none` (aucune amitié, ou demande en attente) | `null` |

`private` (`realName`, `birthDate`, `email`) n'est **jamais** renvoyé par cette route : seul son propriétaire le voit, via `GET /v1/me`.

| Status | `code` | Quand |
|---|---|---|
| 404 | `user_not_found` | id inconnu **ou mal formé** (même réponse) |

---

## Socket.IO

Connexion avec l'access token dans le handshake :

```js
io(APP_BASE_URL, { auth: { token: accessToken, client: 'MusicRoom/1.2.0 (android; Pixel 7)' } });
```

`client` est facultatif et sert uniquement aux logs : même format que `User-Agent`, sur toutes les plateformes (un navigateur ne peut pas ajouter d'en-tête à un WebSocket).

| Cas | Résultat |
|---|---|
| token valide | connexion acceptée ; `socket.data.userId` = `sub`, `socket.data.deviceId` = `did` |
| token absent, invalide ou expiré | événement `connect_error` avec `err.message === "unauthorized"` |

En cas de `connect_error: unauthorized`, l'app fait un refresh puis se reconnecte avec le nouveau token. Le token n'est vérifié qu'au handshake : une connexion déjà ouverte n'est pas coupée quand l'access token expire, mais elle l'est à la déconnexion (`DELETE /v1/sessions/current`, `DELETE /v1/devices/:id`), et au changement ou à la réinitialisation du mot de passe.

**Limite connue** : le handshake ne vérifie que l'access token. Un client qui le détient encore peut se reconnecter après une coupure, jusqu'à son expiration (≤ 15 min), comme il peut encore appeler l'API pendant ce délai. Ce délai borne l'exposition ; le refresh, lui, est révoqué immédiatement.

## Récapitulatif

| Méthode | Route | Auth | Succès |
|---|---|---|---|
| POST | `/v1/users` | non | 202 |
| POST | `/v1/users/verify-email` | non | 204 |
| POST | `/v1/users/verify-email/resend` | non | 202 |
| POST | `/v1/sessions` | non | 200 `session` |
| POST | `/v1/sessions/oauth` | non | 200 / 201 `session` |
| POST | `/v1/sessions/refresh` | non | 200 `session` |
| DELETE | `/v1/sessions/current` | Bearer | 204 |
| POST | `/v1/password-resets` | non | 202 |
| POST | `/v1/password-resets/confirm` | non | 204 |
| GET | `/v1/me` | Bearer | 200 `me` |
| PATCH | `/v1/me` | Bearer | 200 `me` |
| PUT | `/v1/me/password` | Bearer | 204 |
| PUT | `/v1/me/oauth/google` | Bearer | 200 `me` |
| DELETE | `/v1/me/oauth/google` | Bearer | 200 `me` |
| PUT | `/v1/me/subscription` | Bearer | 204 |
| GET | `/v1/devices` | Bearer | 200 |
| PATCH | `/v1/devices/:id` | Bearer | 200 `device` |
| DELETE | `/v1/devices/:id` | Bearer | 204 |
| GET | `/v1/genres` | Bearer | 200 |
| GET | `/v1/users/:id` | Bearer | 200 profil |
