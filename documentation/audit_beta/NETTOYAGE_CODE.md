# Rapport d'assainissement du code — préparation bêta

Session **zaya-app-e7**. Domaine : sections 7 et 10 A, B, D, E, F, G. Fichiers propres : `pubspec.yaml`,
`assets/`, `android/`. Toute suppression dans `lib/` est annoncée d'abord au propriétaire du domaine.

Point de restauration : étiquette Git `avant-nettoyage-2026-12-09` (sur `e00ff9b`). Étiquette de départ de la
mission : `avant-audit-beta-2026-12-09`.

Dernière mise à jour : **2026-12-09**.

---

## 1. Corrections effectuées (mes fichiers, vérifiées)

### 1.1 Paquets Flutter inutilisés retirés de `pubspec.yaml`

| Paquet retiré | Preuve d'inutilité |
|---|---|
| `file_picker: ^13.4.1` | `git grep` sur tous les `.dart` suivis : **0 référence**. L'envoi de médias en messagerie utilise `image_picker` (`features/chat/chat_screen.dart`). (Une branche expérimentale non fusionnée `.claude/worktrees/appels-ui` l'utilise encore, mais avec son propre `pubspec`.) |
| `flutter_local_notifications: ^23.0.3` | `git grep` sur tous les `.dart` suivis : **0 référence**. L'affichage des notifications est assuré par le service Android natif (`ZayaFirebaseMessagingService` + `ZayaNotificationChannels` + `ZayaNotificationImages`, via `NotificationCompat`). Seule référence native : `GeneratedPluginRegistrant.java`, auto-généré et régénéré au `pub get`. |

**Effet** : `flutter pub get` a retiré **13 dépendances** au total (les 2 directes + transitives :
`file_picker_darwin/linux/web/platform_interface`, `windows_file_picker`,
`flutter_local_notifications_linux/web/windows/platform_interface`, `timezone`). Le rapport « packages obsolètes »
passe de **45 à 37**. `pubspec.lock` : **-104 lignes**.

**Vérifié** : `flutter analyze lib/` → **121 problèmes, tous de niveau `info`** (aucune erreur, aucun avertissement).
Le retrait n'a introduit **aucune** erreur de compilation.

### 1.3 Asset image inutilisé retiré

`assets/for_you/couple_roses_compliment.png` (**824 Ko**) supprimé. Preuve : `git grep` sur tout le dépôt suivi
(`.dart`, `.yaml`, `.md`, `.kt`, `.xml`) → **0 référence** (ni chemin complet, ni nom de base, ni construction
dynamique). Ajouté dans un ancien commit groupé (`86695d4`), jamais câblé. Était pourtant embarqué dans l'APK
(`assets/flutter_assets/.../couple_roses_compliment.png`). Le dossier `for_you/` garde `couple_romantique.png`
(utilisé, `for_you_tab.dart:372`). Réversible via git si un usage était prévu (signalé à zaya-app-90).

### 1.2 Manifeste Android — `<queries>` mortes retirées

`android/app/src/main/AndroidManifest.xml` : suppression des requêtes d'intention `android.intent.action.TTS_SERVICE`
et `android.speech.RecognitionService`. Ce sont des restes de l'écran **Destiny** vocal, retiré le 08/12/2026
(décision **C33** : aucune synthèse ni reconnaissance vocale ; dépendances `flutter_tts`, `speech_to_text`,
`model_viewer_plus` déjà supprimées). La requête `PROCESS_TEXT` (utilisée par le moteur Flutter) est conservée.

---

## 2. Anomalies trouvées hors de mon domaine (signalées, non corrigées par moi)

Ces fichiers ne sont pas dans mon périmètre (`lib/`, `test/`). Signalés aux sessions concernées.

| Fichier | Problème | Statut | À traiter par |
|---|---|---|---|
| `test/notifications_test.dart:122` | Assertion périmée : cherche le bouton « Tout marquer comme lu » **retiré volontairement** au commit `b4f381a`. Fait échouer le test (sinon 51/1). Régression de test, pas de l'appli. | ÉCHEC (préexistant) | interface / notifications (zaya-app-90) |
| `test/app_flow_test.dart:153` | Référence `startSignUp` qui n'existe plus → erreur de compilation du test. | ÉCHEC (préexistant) | inscription (zaya-app-90) |
| `test/_apercu/boutique_apercu_test.dart` | Non suivi par git ; référence la Boutique supprimée (décision C21 : `shop_screen.dart`, `ShopItem`, `ShopCatalog` n'existent plus). ~27 erreurs d'analyse. Artefact d'aperçu local. | À supprimer (fichier local) | propriétaire de l'aperçu |

Lints `info` récurrents dans `lib/` (non bloquants, candidats à un passage groupé par la session interface) :
`use_build_context_synchronously`, `prefer_const_constructors`, `unnecessary_underscores`.

---

## 3. Pistes identifiées, NON encore traitées (à vérifier avant action)

- **`camera_android: 0.10.13`** épinglé en `direct main` : implémentation Android de `camera` (selfie de
  vérification + ML Kit). Aucun import direct, mais retrait **risqué** (pourrait changer la version résolue de
  l'implémentation de caméra). **Ne pas retirer sans test caméra dédié sur le téléphone.**
- **Taille de l'APK (95 Mo) — constat majeur, chiffré.** L'APK embarque **3 ABI** malgré
  `flutter build apk --target-platform android-arm64`. Vérifié en décompressant
  `ZAYA_20261209_1832_e00ff9b_plus1.apk` (tailles **compressées** dans l'APK) :

  | ABI | Taille compressée | Appareils |
  |---|---|---|
  | `arm64-v8a` | 45,3 Mo | téléphones 64 bits (cible) |
  | `x86_64` | **24,8 Mo** | émulateurs uniquement — **poids mort** |
  | `armeabi-v7a` | 11,7 Mo | téléphones 32 bits anciens |

  **Cause** : `--target-platform android-arm64` ne restreint que les libs **Flutter** (`libapp.so`, `libflutter.so`,
  présentes en arm64-v8a seulement, vérifié). Les libs natives des **plugins** (LiveKit/WebRTC
  `libjingle_peerconnection_so.so` ~12/16/7 Mo, ML Kit `libface_detector_v2_jni.so` ~8,5 Mo) sont livrées pour
  **toutes** les ABI, car le drapeau ne les touche pas.

  **Sous-constat critique (moteur Flutter manquant pour 32 bits).** Vérifié : seule `arm64-v8a` contient le moteur
  Flutter (`libflutter.so` + `libapp.so`). `armeabi-v7a` et `x86_64` ne contiennent que des libs de plugins (WebRTC,
  ML Kit) **sans moteur** → elles **ne peuvent pas exécuter l'application** (plantage au lancement). Les deux sont donc
  aujourd'hui du poids mort. `liblivekit_ffi.so` n'existe d'ailleurs qu'en arm64.

  **Correctif — `ndk.abiFilters` NE MARCHE PAS ici (vérifié).** Première tentative avec
  `defaultConfig { ndk { abiFilters += listOf("arm64-v8a", "armeabi-v7a") } }` : build réussi, mais l'APK
  (`ZAYA_20261210_0656_d3eaf0a.apk`, 95 Mo) contenait **toujours les 3 ABI** (x86_64 24,8 Mo intact). Avec
  `flutter build apk --target-platform android-arm64`, le greffon Flutter ignore ce filtre pour les `.so` des plugins.

  **Correctif réel appliqué** : exclusion à l'empaquetage, qui agit en fin de chaîne et n'est pas contournée :
  ```
  android { packaging { jniLibs { excludes += listOf("**/x86/**", "**/x86_64/**") } } }
  ```
  Retire x86/x86_64 (**−24,8 Mo** attendus, APK ~70 Mo). `armeabi-v7a` conservé (décision zaya-app-95, bêta Guinée) ;
  l'exclusion des téléphones 32 bits est une décision du **propriétaire**, qu'il lui signale. À revérifier par
  décompression du prochain APK.

  **Reste à faire pour que le support 32 bits soit RÉEL** (côté outil de build, zaya-app-95) : construire avec
  `--target-platform android-arm,android-arm64` (au lieu de `android-arm64` seul) pour que le moteur Flutter v7a soit
  produit. Sans ce changement, l'APK embarque 11,7 Mo de libs v7a non exécutables. Alternative plus légère si le
  propriétaire accepte le 64 bits seul : `abiFilters = ["arm64-v8a"]` → APK ~59 Mo.

  **Attention AAB Play Store** : retirer ce filtre `abiFilters` au moment de produire un App Bundle — le Play Store
  livre déjà la bonne ABI par appareil, et un filtre en dur exclurait des appareils.

- **Assets `.png` lourds** dans `for_you/` et `illustrations/` (couple_roses 841 Ko, couple_romantique 763 Ko,
  likes 657 Ko…) : conversion en WebP possible (gain estimé 50-70 % par image). À évaluer avec la session interface
  (qualité visuelle, identité de marque à préserver).

---

## 4. Erreurs silencieuses et secrets (section 10 F) — résultats

### 4.1 Secrets et clés — RAS (positif)

- `android/` et `pubspec.yaml` : aucun secret, aucune clé. `AndroidManifest.xml` utilise l'ID AdMob **de test** de
  Google (le vrai passe au build via `-PadmobAppId`), publicités désactivées tant que `ads_admob_enabled = false`.
  `allowBackup=false`, `networkSecurityConfig`, `dataExtractionRules` présents — bon pour la sécurité des sessions.
- `lib/` : l'URL et la clé Supabase viennent de `String.fromEnvironment` (`main.dart:22-23`, via
  `--dart-define-from-file=env.staging.json`), avec la clé **publishable** (anon, sûre côté client). **Aucune clé en
  dur.** Les correspondances « secret/key » trouvées sont des regex de filtrage de messages (`models.dart`), pas des
  secrets.

### 4.2 Valeurs codées en dur (AGENTS.md : prix/WhatsApp/quota interdits en dur) — conforme

- **Prix** : aucun prix en dur. Les champs `*Gnf` (`subtotalGnf`, `totalGnf`, `compareAtGnf`…) sont des données
  serveur ; `formatGnf` n'est qu'un formateur. Conforme à C7.
- **WhatsApp** : non codé en dur. `help_screen.dart` lit le numéro depuis `app_config` (`support_whatsapp`, vide par
  défaut → bouton masqué, C9) et ouvre `https://wa.me/$number`.
- **Quotas** : non trouvés en dur côté mobile (viennent du serveur).
- Mineurs (non bloquants) : préfixe `+224` codé en dur dans la saisie/format du téléphone (cohérent avec C10 :
  Guinée uniquement) ; `playStoreUrl` codé en dur (`profile_menu_widgets.dart:13`, lien propre du magasin). Les deux
  deviendront configurables si l'app s'ouvre à d'autres pays.

### 4.3 Try/catch muets — majoritairement intentionnels

13 blocs `catch (_) {}` dans 7 fichiers `lib/`. Échantillon examiné (`supabase_repository.dart`, `app.dart`) :
tous **commentés et délibérés** — lectures d'enrichissement du profil qui ne doivent pas bloquer l'accès au compte,
nettoyage de cache (`_clearCachedProfile`), repli hors-ligne au démarrage à froid. Pattern best-effort légitime, pas
du masquage d'erreur. **Aucun `print()` de débogage oublié** (seul `debugPrint`, retiré en release).

**Recommandation** (pour zaya-app-d5 / zaya-app-90, propriétaires de `lib/`) : revoir spécifiquement les 5 catch
vides de `supabase_repository.dart` (lignes 189, 193, 202, 206, 280) pour confirmer qu'aucun n'avale un échec
d'**écriture** (un échec de lecture best-effort est acceptable, un échec d'écriture silencieux ne l'est pas).

---

## 5. Vérifications lancées

- `flutter analyze` (arbre complet, baseline) : 148 problèmes, dont erreurs uniquement dans les 2 fichiers de test
  cités en §2.
- `flutter analyze lib/` après nettoyage : **121 problèmes, tous `info`**. Aucune régression.
- `flutter pub get` après nettoyage : OK, 13 dépendances retirées.
- `flutter test` (notifications, models, demo_repository, conversations) : 51 passés, 1 échec = l'assertion périmée
  §2 (sans rapport avec mon changement).
- `flutter build apk` : **non lancé** (réservé à zaya-app-95 ; un « partie terminée » lui est envoyé).
