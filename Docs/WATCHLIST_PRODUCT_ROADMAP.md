# WATCHLIST – produktkrav och utvecklingsplan

Senast uppdaterad: 2026-11-27

Detta dokument är projektets beständiga kravspecifikation. Nya utvecklingspass ska läsa och uppdatera dokumentet i stället för att förlita sig på lösryckta chattmeddelanden.

## Produktvision

WATCHLIST ska vara en komplett, personlig film- och serietjänst: upptäckt, bibliotek, tittarhistorik, serieprogress, premiärbevakning och rik titelinformation. Det ska kännas som en färdig premiumapp, inte en enkel lista med filmaffischer.

## Visuell riktning

- iPhone först; iPad ska fungera responsivt.
- Mörk, filmisk premiumdesign.
- Bas: svart, grafit och kolgrått. Accent: orange.
- Ingen grön accent som del av WATCHLISTs visuella profil.
- Tydlig typografisk hierarki, högkvalitativa affischer/bakgrunder, väl avvägd luft och konsekventa komponenter.
- Inspireras av BingeBases informationsdjup och navigering, men kopiera inte deras gränssnitt. Behåll WATCHLISTs egen identitet.
- Vågräta hyllor/karuseller där det minskar vertikal överbelastning.

## Startsida

- Hero-karusell med flera populära, nya och kommande filmer och serier; inte en enda statisk titel.
- Balansera filmer och serier i alla rekommendationsytor.
- Sektioner: Fortsätt titta, Pågående serier, Up Next, Ikväll kanske?, Trendande, Populärt, För dig, Dolda pärlor, Nya på streaming, Kommande premiärer och Din lista.
- Varje hylla ska kunna öppnas via Visa alla till en egen fullständig lista med relevant sortering och filter.
- Fortsätt titta visar titlar med statusen Tittar på och för serier visas nästa osedda avsnitt utifrån sparad avsnittsprogress.\n- Up Next visar nästa osedda avsnitt i serier med statusen Tittar på eller Bevakar. Det är en egen vågrät avsnittshylla och ska inte blandas ihop med Din lista.
- Visa nästa avsnitt, avsnittsdatum och progress där uppgifterna finns.
- Fortsätt titta ska kunna återuppta rätt serie/avsnitt.
- Hero och rekommendationshyllor ska länka till detaljsidan.

## Detaljsida

Bygg en rik men tydligt strukturerad detaljsida. Undvik en enda oändlig vy; använd kompakt titelheader och tydlig intern navigering/flikar, exempelvis Översikt, Avsnitt, Rollista och Recensioner.

### Titelheader och status
- Stor bakgrundsbild, affisch, titel, tagline, typ och grundmetadata.
- Status: Kommande, Vill se, Bevakar, Tittar på, Sedd och relevanta statusar för avslutade/nedlagda serier.
- Snabbåtgärder: Track/status, favorit, egna listor, personlig recension/betyg och mer.
- Bilden får avsiktligt gå kant till kant; övrigt innehåll får inte orsaka horisontell overflow eller hamna bakom navigation/tab bar.

### Betyg
- Visa TMDB, IMDb och Rotten Tomatoes när verifierbara uppgifter och tillåtna datakällor finns.
- Visa källans namn/logotyp, betygsskala och antal röster när tillgängligt.
- Eget WATCHLIST-betyg separat.
- Hitta aldrig på saknade värden och märk aldrig om en källa till en annan. Undersök licens/API-villkor innan extern integration.

### Metadata och innehåll
- Synopsis/tagline, genre, premiärdatum, speltid, språk, land, nätverk/streamingtjänst.
- Rollista och produktion: skådespelarbilder, rollnamn, regissör, manusförfattare, skapare, produktionsbolag.
- Streaming, hyr- och köpalternativ med svensk region där det finns data.
- Trailer/video med stor förhandsbild och inbäddad uppspelning när leverantören tillåter det; erbjud extern öppning som reserv.
- Recensioner i vågrät karusell, med möjlighet att läsa hela recensionen.
- Liknande filmer/serier och relaterade titlar.

## Säsonger och avsnitt

- Säsongskort med antal avsnitt, sedda avsnitt och progress.
- Avsnittsbild från TMDB bredvid avsnittsnamn och metadata.
- Visa avsnittsnummer, titel, datum, längd, beskrivning och avsnittsbetyg när det finns.
- Markera/avmarkera enskilt avsnitt.
- Markera hela säsongen som sedd.
- Återställ hela säsongen.
- Tydlig progress för hela serien och per säsong.
- Up Next ska hitta nästa osedda relevanta avsnitt och visa kommande avsnitt när datum finns.
- Åtgärder för omtittning får inte oavsiktligt ändra vanlig sedd-status.

## Bibliotek och historik

- Statusfilter: Vill se, Bevakar, Tittar på och Sedd; filter för filmer/serier.
- Omslag ska visa diskret sedd-markering och serieprogress.
- Grid/listvy, sökning och sortering.
- Egna listor och favoriter.
- Tittarhistorik ska visa separata visningstillfällen.
- Kunna ta bort en enskild omtittning, ångra felregistrering och rensa alla omtittningar för en titel med tydlig bekräftelse.
- En feltryckning får aldrig radera hela historiken.
- Spara ändringar robust och visa begripliga fel. Skydda befintliga SwiftData-poster och användardata.

## Premiärkalender

- Ersätt den nuvarande trånga månadsvyn där premiärlistan får för lite höjd.
- Kompakt datum-/veckoväljare högst upp och en stor premiärlista som får huvuddelen av skärmen.
- Agenda/vecka/månad som alternativa lägen.
- Gruppera premiärer per datum.
- Visa affisch, titel, typ, premiärdatum och betyg.
- Filter för film, serie, digital premiär och biopremiär.
- Påminnelser med tydlig status och möjlighet att ändra/ta bort.
- Svensk region när datakällan stödjer den.

## Dataintegritet och teknik

- Nuvarande app använder SwiftUI och SwiftData; bevara befintliga modeller och användardata.
- Ingen destruktiv schemaändring eller databasradering som felsökningsgenväg.
- Vid sparfel: rollbacka ändringar säkert och rapportera begripligt.
- Undvik dubbelregistrering i historik vid bulkåtgärder.
- Testa migrationer och återställning om datamodeller måste ändras.
- TMDB-data ska tydligt attribueras. Externa betygskällor kräver separat verifierad integration.
- iOS Build och enhets-IPA ska passera innan en ny IPA levereras.
- Leverera den verifierade .ipa-filen direkt, inte enbart ett ZIP-arkiv.

## Prioriterad utvecklingsordning

1. Stabilisera detaljsidan och lagringsfel (inklusive tidigare `default.store`-fel).
2. Säsongshantering: bulkmarkering, återställning, avsnittsbilder och korrekt progress.
3. Pågående serier och Up Next på startsidan.
4. Rikare detaljsida: flikar, metadata, rollista, videospelare och recensioner.
5. Hero-karusell och blandade film-/seriehyllor.
6. Fullständiga Visa alla-sidor för startsidans hyllor.
7. Bibliotekets sedd-markeringar och historikåtgärder.
8. Premiärkalender med större premiäryta.
9. Externa betygskällor efter verifiering av API/licensvillkor.

## Status vid dokumentets skapande

- Repository: `72cbbw422f-alt/watch`.
- Senast levererade IPA: 137.
- Senaste större detaljsidesändring: inbyggd YouTube-spelare, horisontell TMDB-recensionskarusell och avsnittsbilder.
- Senaste kodändring efter IPA 137: säsongsmeny med Markera hela säsongen som sedd och Återställ säsongen.
- Commit: `7fd4a5eb1cb4249ec054e5b1a276b18c71d68d57`.
- iOS Build #441 startad; simulatorbygget har passerat och enhetstester körs.
- Tidigare rapporterat fel `default.store` är ännu inte verifierat löst och ska felsökas separat utan risk för användardata.
\n\n## Senaste status – 2026-11-28\n\n- IPA #140 byggd och verifierad för commit `ae9aaa334c627eda1603b6003019c3102c5a04c1`. Bulkmarkering av säsong skapar historikhändelser utan dubbletter.\n- Up Next på startsidan begränsas nu till serier med status `Tittar på` eller `Bevakar`. Serier som enbart har status `Vill se` ska inte räknas som aktivt följda.\n\n\n## Progressuppdatering – Fortsätt titta 2026-11-28

- Uppdateringsnyckeln för Fortsätt titta omfattar nu även sparad avsnittsprogress.
- När användaren markerar eller återställer ett avsnitt ska startsidans nästa-avsnittsinformation laddas om, även om listan över aktiva serier är oförändrad.
- Ändringen ska verifieras i CI tillsammans med hero-karusellen.

## Utvecklingsstatus – hero 2026-11-28

- Startsidan har nu en första implementation av en horisontell hero-karusell med upp till fem utvalda titlar.
- Urvalet växlar mellan film och serie när datatillgången tillåter det, med bibehållen starttitel från trendflödet.
- Varje hero-kort öppnar titelns detaljsida och använder bakgrundsbild med gradient, metadata och tydlig CTA.
- Simulatorbygge och enhetstester ska verifieras i CI innan ändringen betraktas som tekniskt godkänd. Ingen IPA-testning planeras för denna ändring.

## Startsida – förtydligande 2026-11-28\n\n- `Fortsätt titta` är användarens aktiva pågående titlar (`Tittar på`). För serier visas första avsnittet som ännu inte markerats som sett.\n- `Up Next` är en horisontell avsnittshylla för nästa osedda avsnitt i serier med statusen `Tittar på` eller `Bevakar`. Den ska inte vara en lista över kommande TV-sändningar eller sparade filmer.\n

## Import från Seenr – krav och verifierat källformat 2026-11-28

Målet är en separat Seenr-importör som konverterar exportformatet `seenr-export/2` till WATCHLISTs befintliga backup-/importmodell. Den ska inte ändra eller ersätta den generella JSON-backupimporten.

### Verifierat i användarens export
- Exportfilen är JSON, cirka 11,3 MB, med formatidentifieraren `seenr-export/2`.
- Biblioteket innehåller separata `shows` och `movies`-arrayer. Titelposter har bland annat `tmdb_id`, `title`, `year`, `status`, `rating`, `review`, `favorite`, `added_at`, samt för serier `episodes_watched` och `plays`.
- `episode_watches` innehåller avsnittsprogress med `show_tmdb_id`, säsong, avsnittsnummer, avsnitts-ID, visningsdatum, antal visningar och datumlista.
- `viewings` innehåller individuella film- och avsnittsvisningar. Avsnitt har `work.tmdb_id`, `work.show_tmdb_id`, `work.season`, `work.episode`, titel och `watched_at`.
- Exporten innehåller också andra Seenr-moduler och metadata. De ska inte importeras som om de vore film-/seriedata.

### Importregler
- Kontrollera formatversion och obligatoriska fält innan någon ändring i SwiftData.
- Mappa Seenr-statusar uttryckligen; okända statusvärden ska redovisas och inte gissas.
- Bevara TMDB-ID, titel, år, personligt betyg, recension, favorit och datum när målfälten stöder dem.
- Skapa avsnittsprogress från `episode_watches`; använd inte enbart summeringen `episodes_watched` för att hitta på avsnittsidentiteter.
- Skapa separata historikhändelser från `viewings`. Omtittningar måste förbli separata händelser och stabila identiteter måste förhindra dubbelimport.
- Om en visning saknar datum eller obligatorisk identitet ska den räknas som ej importerbar och visas i rapporten.
- Förhandsgranskning ska visa bibliotekstitlar, avsnittsprogress, filmvisningar, avsnittsvisningar, dubbletter, okända statusar och poster som inte kan mappas.
- Importen ska vara additiv och transaktionell: lokala poster får inte skrivas över eller raderas. Samma export ska kunna importeras två gånger utan att skapa dubbletter.
- Stora filer ska läsas effektivt och UI får inte blockeras under analysen.

### Testplan
1. Fixture-tester för ett minimalt Seenr-exempel med film, serie, avsnittsprogress, flera visningar av samma film/avsnitt, betyg, recension och favorit.
2. Test för verklig exportstruktur och formatidentifierare.
3. Idempotens: importera samma fixture två gånger och verifiera oförändrat antal poster efter första importen.
4. Testa okänd status, saknade datum, felaktiga TMDB-ID:n och korrupt JSON.
5. Testa stor export och verifiera att förhandsgranskningen inte låser gränssnittet.
6. Kör full CI innan en IPA lämnas ut för fysisk testning.

### Nästa implementation
- Lägg till `SeenrExportDecoder` / `SeenrImportService` som ett fristående lager.
- Utöka förhandsgranskningen med Seenr-specifika räknare och importvarningar.
- Koppla importörens resultat till befintlig additiv merge först efter validering.
- Behåll den befintliga WATCHLIST-backupimporten oförändrad.


### Seenr-import – implementation status 2026-11-28

- Added `SeenrExportDecoder` for `seenr-export/2`, with explicit format validation, title/episode/viewing decoding and warnings for malformed records.
- Added a separate `SeenrImportService` with additive SwiftData merge and deterministic history-event identities.
- Connected Seenr detection to the existing JSON file-import flow. Existing WATCHLIST backup import remains a separate path.
- Preview now reports new/matching titles, episode states, episode/movie viewing events, skipped titles and unknown-status warnings.
- Episode progress is derived from both `episode_watches` and individual episode viewings; duplicate dates across the two sources are collapsed.
- Movie and episode viewing dates from both `viewings` and title/episode date arrays are merged with stable identities.
- Added decoder tests and a merge/idempotency test covering duplicate source records and rewatch dates.
- CI for the first integrated flow at commit `d25ed82` passed. Follow-up history reconciliation and additional merge tests are in the current CI queue; do not mark the importer release-ready until the latest commit's tests pass.
- Known limitation to resolve before release: Seenr statuses without a direct WATCHLIST equivalent (for example dropped titles) are intentionally skipped and reported. The current WATCHLIST model has no dropped status.
- The Seenr file is now read and decoded in a background task; the security-scoped file access remains active until that work finishes. The existing WATCHLIST backup path is also read off the main thread before its normal decode/preview.


### Seenr-import follow-up – 2026-11-28

- Added persistent storage for season- and episode-level Seenr ratings, including score, review, spoiler flag and timestamp. These records are preserved for later presentation in detail pages; they are not yet displayed as rating UI.
- Added rating fixture data to decoder and merge/idempotency tests. The tests now verify that a rating is imported once and not duplicated by a second import.
- The import preview and completion summary now include the count of imported season/episode ratings.
- File reading and Seenr decoding now run in a detached background task. Security-scoped access is held until the task completes, and the existing WATCHLIST backup import remains supported.
- Latest iOS Build/test runs are queued for the new changes. Do not mark the importer release-ready until the newest accumulated commit passes CI and a migration/startup check is completed.


### Seenr-import validation additions – 2026-11-28

- Movie history now includes the Seenr `first_watched_at` field when the `dates` array is empty or does not contain that date.
- Added a fixture assertion for this fallback.
- Added a SwiftData store-opening test that creates a store using the pre-rating model set, then opens it using the current model set with `ImportedWorkRating`. CI must confirm whether this additive schema change opens cleanly.
- The current importer remains in validation; no IPA should be produced for user testing until the latest full test run passes.


### Senaste importskydd – 2026-11-28

- Förhandsgranskningen visar importvarningar innan användaren bekräftar sammanslagningen.
- Importen räknar felaktiga titel- och betygsposter och redovisar att de har hoppats över.
- Om Seenrs antal visningar överstiger antalet faktiska sparade datum visas en varning. Importören skapar inte påhittade historikhändelser för visningar utan datum.


## CI-verifiering – 2026-11-28

- Commit `4e2582997c5cc2debbb77043a3ac83d1949b5fca` passerade iOS Simulator-build och samtliga enhetstester i GitHub Actions (run `46161485684`).
- Samma commit passerade fysisk iOS-build, IPA-paketering och strukturell verifiering (run `46162372857`). Detta är en teknisk byggverifiering, inte ett godkännande för användartest eller release.
- Ingen IPA-testning med användaren har genomförts eller ska påbörjas innan appen bedöms redo och användaren uttryckligen godkänner teststart.

## CI-verifiering – episodprogress 2026-11-28

- Commit `82347505b14f29cef3032c65ce9cb1aa8a939884` passerade iOS Simulator-build och samtliga enhetstester i GitHub Actions (run `46166032080`).
- Testet verifierar att en redan sedd episod behåller sitt ursprungliga `watchedAt`-datum när samma sedd-status sätts igen. Detta skyddar historiken vid bulkmarkering av säsong.
- Fysisk Release-build utan signering och IPA-paketering passerade för samma commit (run `46167082329`). Ingen användartestning har genomförts eller påbörjats.
- Granskning av säsongsåtgärderna bekräftar att bulkmarkering skapar historikhändelser endast vid övergång från osedd till sedd, att återställning av säsong inte raderar historiska visningstillfällen och att sparfel har rollback-försök.


## Rollista och personprofiler – 2026-11-28

- Rollistan hämtas från TMDB:s credits-endpoint och visas som en vågrät karusell på detaljsidan.
- Tryck på en skådespelare öppnar en separat profilvy med porträtt, biografi, födelsedatum och födelseort när uppgifterna finns.
- Filmografin hämtas vid behov från TMDB:s combined credits-endpoint och blandar filmer och TV-serier. Varje post visar titel, typ, år, affisch och roll när uppgifterna finns.
- Persondata hämtas först när profilen öppnas; detaljsidans rollista laddar inte en separat filmografi för varje person.
- Profilfunktionens implementation passerade iOS Build och enhetstester för commit `fede7a7ad9b4b2e70c77c0276ec49ef9ee989017` (run `46186130419`). Release-build och IPA-paketering passerade också (run `46186830575`). Detta är byggverifiering, inte användartest.
- Nya avkodningstester för persondetaljer, blandad film-/serie-filmografi, valfria fält och unika identiteter har lagts till i `Tests/TMDBPersonProfileTests.swift`. Dessa tester väntar på CI-verifiering.


## Produktionsroller och kreatörsprofiler – 2026-11-28

- Credits-modellen utökas med TMDB:s crew-data, utan att ändra befintlig rollisteladdning.
- Detaljsidan visar relevanta produktionsroller (regissör, manusförfattare, manus, berättelse, skapare och exekutiv producent) i en separat vågrät sektion.
- Personkort öppnar samma profilvy som skådespelarna, med biografi och samlad filmografi.
- Crew filtreras till prioriterade roller och dubbletter av samma person/roll tas bort.
- CI-verifiering inväntas; detta är inte användartestat.


## Upptäcktslistor – implementation påbörjad 2026-11-28

- Ny fullskärmsvy för upptäcktslistor med responsivt affischrutnät, filter för Alla/Filmer/Serier, antal titlar och pull-to-refresh.
- Samlingssidorna Trendande, Populärt och Dolda pärlor använder separata TMDB-flöden.
- Populärt hämtar både `/movie/popular` och `/tv/popular` och blandar resultaten i en gemensam lista.
- Startsidan har fått Visa alla-ingångar för Trendande och Dolda pärlor. Populärt-flödet exponeras som en egen samlingssida och ska kopplas till sin startsideshylla när den hyllan införs.
- Ny kod är ännu inte CI-verifierad. Ingen IPA-testning är genomförd eller planerad i detta steg.


## Historik och årsöversikt – status 2026-11-28

- Visningshistoriken har säker borttagning av ett enskilt film- eller avsnittsvisningstillfälle via svepåtgärd eller snabbmeny. Åtgärden kräver bekräftelse och ska inte ändra titelns sedda-status eller andra historikhändelser.
- Om SwiftData-sparningen misslyckas görs rollback och ett felmeddelande visas.
- Årsöversikten fanns redan med totalantal visningstillfällen, unika filmer, unika avsnitt, ytterligare visningstillfällen/omtittningar, månadsfördelning och topplistor.
- Förtydligat topplistan för serier: den visar antal registrerade visningar, inte antal unika avsnitt. Serietitlar hämtas enbart från TV-poster för att undvika eventuell ID-kollision med filmer.
- Säker borttagning av enskilt visningstillfälle passerade iOS Build/test för commit `4938787613cdba57622f29f01911875b1738d374` (run `46197217283`) och IPA-paketering (run `46197564097`). Detta är teknisk verifiering, inte användartest.
- Förtydligandet i årsöversikten är implementerat i commit `8cbede8ac2ddb688df343c964a00ce1a2c0daec2`; CI-verifiering inväntas.
- Ingen IPA-testning med användaren har genomförts eller påbörjats.


### Omtittningar – säker rensning per titel/avsnitt 2026-11-28

- Visningshistoriken har nu en snabbmenyåtgärd för att rensa extra visningstillfällen för samma film eller samma specifika serieavsnitt.
- Åtgärden visas bara när fler än ett visningstillfälle finns för verket/avsnittet.
- Den äldsta registrerade visningen behålls; endast efterföljande visningar tas bort.
- Bekräftelsedialogen förklarar att första visningen och titelns sedda-status bevaras.
- Separat åtgärd för att ta bort ett enskilt visningstillfälle finns kvar.
- Ändringen är implementerad men inväntar CI-build och tester. Ingen användartestning eller IPA-testning har genomförts.


### Historikskydd – deterministisk rensning av omtittningar 2026-11-29

- Urvalet av extra visningstillfällen har flyttats till den gemensamma funktionen `WatchHistoryCleanup.additionalEventsToDelete`.
- Funktionen behåller den tidigaste registrerade händelsen och väljer bort övriga. Vid identiska tidsstämplar används händelsens stabila UUID som utslagsregel, så samma händelse behålls deterministiskt.
- Film- och avsnittshistoriken använder samma urvalslogik.
- Nya tester täcker ordningsoberoende, lika tidsstämplar, en ensam händelse och tom historik.
- Ett separat SwiftData-test verifierar att återställning av avsnittsprogress inte raderar historikhändelsen.
- Kod och tester är incheckade; CI-verifiering för den senaste samlade ändringen inväntas. Ingen fysisk IPA-testning har genomförts.


## Biblioteksstatus – idempotenta statusändringar 2026-11-29

- `LibraryEntry.status` uppdaterar nu `dateUpdated` endast när statusvärdet faktiskt ändras.
- Att välja samma status igen ska inte ge sken av att posten nyligen ändrats.
- Ett enhetstest verifierar att status och ursprunglig tidsstämpel bevaras vid en identisk statusändring.
- Kodcommit: `b8a3041d`.
- Testcommit: `73a97f45`.
- CI-verifiering väntar; funktionen är inte markerad som färdig för användartest.


## Bibliotek – säkrare snabbåtgärder 2026-11-29

- Affischkortens statusindikator använder nu WATCHLISTs orange accent i stället för grön färg.
- Favorit- och statusändringar sparas med felhantering. Vid sparfel görs rollback och användaren får ett begripligt felmeddelande i stället för att felet sväljs.
- Borttagning från biblioteket kräver nu separat bekräftelse.
- Bekräftelsetexten förtydligar att visningshistoriken inte raderas när biblioteksposten tas bort.
- Kodcommit: `015e6797`.
- CI-verifiering väntar; SwiftData-beteendet är inte markerat som färdigtestat på enhet.


## Bibliotek – synlig serieprogress 2026-11-29

- Biblioteket läser nu sparad EpisodeProgress och visar antal markerade sedda avsnitt på seriekort i både rutnäts- och listvy.
- Räknaren använder endast poster för aktuell TMDB-serie och räknar endast avsnitt med isWatched == true.
- Filmkort påverkas inte. Historikhändelser/omtittningar räknas inte som ytterligare unika sedda avsnitt.
- Kodcommit: c37d12d7.
- CI-verifiering inväntas. Ingen IPA-testning har genomförts.


- Uppföljning: seriekorten visar nu antal sedda avsnitt i förhållande till totalt antal avsnitt när totalen finns sparad (exempelvis 8/22). Om totalantal saknas visas endast antal sedda. Progressräkningen använder en samlad per-serie-uppslagning för att undvika upprepad filtrering per kort. Senaste kodcommit: 9c5d8507; CI inväntas.


## Detaljsida – bekräftad borttagning från biblioteket 2026-11-29

- Borttagning från biblioteket via detaljsidans meny kräver nu en separat bekräftelsedialog.
- Dialogen förklarar uttryckligen att visningshistorik och avsnittsprogress inte påverkas.
- Borttagningen behåller sparfelshantering och försök till återställning.
- Kodcommit: 67a6a4f0.
- CI-verifiering inväntas; ändringen är inte användartestad.


## Detaljsida – rollback av serieinformation 2026-11-29

- Uppdatering av sparat avsnittsantal och information om nästa avsnitt på en befintlig biblioteksserie har fått explicit rollback vid SwiftData-sparfel.
- Föregående värden återställs i minnet innan ett separat återställningsförsök görs. Därmed ligger inte osparade TMDB-värden kvar och riskerar att följa med vid en senare orelaterad sparning.
- Kodcommit: 7811d78a.
- CI-verifiering inväntas; ändringen är inte användartestad.


## Seenr-import – strikt validering av heltalsfält 2026-11-29

- JSON-booleaner kunde tidigare bryggas till NSNumber och feltolkas som heltals-ID (true som 1). Decimaltal kunde också trunkeras till heltal.
- Avkodaren avvisar nu booleaner, icke-finita tal och decimaltal i heltalsfält i stället för att gissa eller ändra identifierare.
- Nya tester täcker booleska och fraktionella TMDB-ID:n samt ogiltiga säsongs-/avsnittsnummer.
- Kodcommit: 01a9edea. Testcommit: fe6f73db.
- CI-verifiering inväntas; Seenr-importen är fortsatt i valideringsfas och inte redo för användartest.

- Komplettering: betygsvärden avvisar nu även JSON-booleaner i stället för att tolka true som betyget 1. Testet för strikt importvalidering täcker detta. Kodcommit: d02055d3; testcommit: 896f0926.


### Seenr-importerad avsnittsprogress – senaste visningsdatum 2026-11-29
- Avsnittsprogress hämtar nu senaste tillgängliga visningsdatum från både `episode_watches.dates`, `episode_watches.watched_at` och separata `viewings`-poster.
- Om en avsnittspost saknar datum men en eller flera historikhändelser finns, används det senaste historikdatumet för progresspostens `watchedAt`.
- Flera verkliga visningar behålls fortfarande som separata `EpisodeWatchEvent`-poster; progressposten representerar endast aktuell sedd-status och senaste datum.
- Test tillagt för avsnittspost utan datum med två separata visningshändelser.
- Kod: `bbf2a9e8`; test: `7ba2c4d5`. CI-resultat inväntas.

## Bibliotek – avgränsad återställning av snabba åtgärder 2026-11-29

- Favoritmarkering och statusbyte i bibliotekets affischrutnät sparar nu föregående värden och återställer endast den ändrade posten om sparningen misslyckas.
- Borttagning från biblioteket försöker återinföra endast den borttagna posten vid sparfel.
- Den tidigare kontextövergripande `modelContext.rollback()` har tagits bort från dessa snabba åtgärder, eftersom den kan kasta bort orelaterade osparade ändringar i samma kontext.
- Kodcommit: `3bb47dbc`.
- iOS Simulator-build och hela enhetstestsviten passerade i CI-körning `46242912517`.
- Ingen IPA har testats på användarens enhet.

## Seenr – migreringstest och transaktionsverifiering 2026-11-29

- Migreringstestet utökades till att skapa ett äldre SwiftData-bibliotek med biblioteksdata, avsnittsprogress, avsnittshistorik och filmhistorik och sedan öppna samma store med det utökade schemat som innehåller `ImportedWorkRating`.
- Testet verifierar att de befintliga posterna och deras identiteter finns kvar efter schemautökningen. Migreringstestet passerade i simulatorn; den separata CI-körningen innehöll ett annat misslyckat test för en ogiltig `allowsSave: false`-konfiguration.
- Det ogiltiga sparfelstestet har tagits bort eftersom SwiftData inte kunde skapa testcontainern på den konfigurationen. Importens rollback vid faktiskt sparfel är därför fortfarande inte direkt verifierad med ett tillförlitligt feltest.
- Importen använder fortsatt `ModelContext.transaction` och har tester för att bevara befintliga lokala titlar, progress och historik samt för idempotent upprepad import.
- Senaste korrigerade testkörning för borttagning av det ogiltiga testet: `a8857ef1`; slutresultat inväntas.
- Seenr-importen är fortsatt i valideringsfas och ska inte betraktas som färdig för användartest.


## Seenr – tydligare varningar för semantiskt ogiltiga poster 2026-11-29

- Förhandsgranskningens varningar kompletterar nu grundläggande JSON-avkodning med semantisk validering.
- Avsnittsvisningar utan serie-, säsongs- eller avsnitts-ID redovisas och importeras inte som historikhändelser.
- Visningshändelser med okänd verkstyp redovisas i stället för att tyst hoppas över.
- Betyg med verkstyper som Watchlist inte stöder eller poäng utanför intervallet 0–10 redovisas uttryckligen.
- Test tillagt för samtliga fyra varningsfall.
- Avkodare: `06dad839`. Test: `f7d73282`.
- iOS Build/test för den senaste koden inväntar resultat. Ingen IPA-testning har genomförts.


## Seenr – korrekt hantering av aggregerade serievärden 2026-11-29

- Varningen om visningar utan datum räknar nu titelbaserade datum endast för filmer. Fältet `plays` på en serie är ett aggregerat serievärde och ska inte tolkas som ett antal individuella filmtillfällen eller datumkrävande serievisningar.
- Avsnittsvisningar kontrolleras separat utifrån avsnittens egna progress- och historikposter.
- Regressionstest med en serie som har `plays: 24` men saknar individuella avsnittsvisningar verifierar att ingen felaktig varning visas.
- Kodcommit: `167c203f`; testcommit: `d4c3ae70`.
- Båda iOS Build-körningarna passerade simulatorbygge och enhetstester: `46246201703` och `46246212166`.
- Seenr-importen är fortsatt i valideringsfas; detta är inte ett godkännande för IPA- eller användartest.


## Seenr – avsnitts-ID och betygskoordinater 2026-11-29

- Avsnittsprogress använder nu TMDB-avsnitts-ID från en detaljerad `viewings`-post när den aggregerade `episode_watches`-posten saknar ett giltigt avsnitts-ID. Titel och sändningsdatum från aggregatet bevaras.
- Säsongs- och avsnittsbetyg valideras mot de koordinater som detaljsidan behöver för att visa dem. Poster utan giltigt serie-ID eller säsongsnummer hoppas över; avsnittsbetyg kräver även ett giltigt avsnittsnummer.
- Förhandsgranskningen redovisar hur många säsongs-/avsnittsbetyg som saknar giltiga koordinater och därför hoppas över.
- Regressionstester täcker både återhämtning av avsnitts-ID från detaljerad visning och att ogiltiga betygskoordinater hoppas över medan ett giltigt betyg importeras.
- Kodcommits: `bcfeae9a`, `e40c6c96`, `ba8812b4`. Testcommits: `2c9cf71a`, `1d0e26f9`.
- Samtliga fem iOS Build-körningar passerade simulatorbygge och enhetstester: `46247289591`, `46247300149`, `46247347860`, `46247358892` och `46247370016`.
- Detta är CI-verifiering. Seenr-importen är fortsatt under bredare integritetsgranskning och är inte ännu godkänd för användartest.


## Bibliotek – begränsad automatisk omslagsreparation 2026-12-02

- Automatisk reparation vid öppning av biblioteket begränsas till högst 24 titlar per tillfälle i stället för att starta TMDB-anrop för hela den saknade omslagsmängden.
- Urvalet prioriterar senast tillagda titlar. En senare visning av biblioteket kan fortsätta med nästa batch.
- `SeenrImportService.hydrateMissingMetadata` behåller obegränsat standardbeteende för andra framtida anrop; begränsningen är explicit för bibliotekets automatiska bakgrundsreparation.
- Syftet är att minska nätverksbelastning och konkurrens med synlig affischinläsning vid första öppning. Faktisk enhetsprestanda måste fortfarande verifieras.
- Kodcommits: 50c938b9, 9d2e919d. CI inväntas.

## Bildpipeline och listvyer – prestandaarbete 2026-12-02

- Samtliga tidigare AsyncImage-användningar i appens SwiftUI-vyer har ersatts med NukeUI LazyImage, så affischer och porträtt använder appens gemensamma bildpipeline.
- Upptäcktsvyn gör en gemensam SwiftData-uppslagning av biblioteksposter och skickar matchad post till respektive affischkort i stället för att varje kort utför en egen @Query.
- Automatisk omslagsreparation vid biblioteksöppning är begränsad till 24 poster per tillfälle för att minska konkurrensen med synliga bildförfrågningar.
- Egna listor återanvänder nu en enda filtrerad och sorterad medlemslista per rad för både antal och omslagsförhandsvisning, i stället för två fullständiga filtreringar.
- iOS Simulator-build och enhetstester passerade för bildpipelineändringarna fram till commit b35474a3 (run 46858217282). Den senaste optimeringen av egna listor är incheckad separat och inväntar egen CI-körning.
- Detta är kod- och CI-verifiering. Laddningstid, minnestryck och scrollflyt måste fortfarande mätas på fysisk enhet innan prestandan kan betraktas som bekräftad.
- Ingen ny IPA har byggts eller skickats för användartest i detta steg.

## Fördröjd reparation och affischnedskalning – 2026-12-02

- Bibliotekets automatiska omslagsreparation väntar nu 1,5 sekund efter att vyn öppnats. Avsikten är att ge de första synliga affischförfrågningarna förtur innan bakgrundsreparationen startar.
- Bibliotekets affischbilder begärs nu via Nuke med en Resize-processor på 360 × 520 pixlar före visning. Det minskar risken att stora originalbilder behöver avkodas fullt ut för små kort.
- Simulatorbygget och enhetstesterna passerade för listoptimeringen i commit 32a4dd7a (run 46866437823). Fördröjningen och nedskalningen har separata CI-körningar pågående/köade.
- Nedskalningen är för närvarande avgränsad till bibliotekets affischer. Övriga affischytor ska flyttas över först efter verifierad kompilering och kontroll av Nuke-processorernas beteende.
- Minnestryck och faktisk scrollprestanda kan inte fastställas från simulator-CI; fysisk enhetstestning återstår.

## Bildprestanda – 2026-12-02

- NukeUI används konsekvent för affisch- och bildhämtning; bibliotekets affischer har verifierad nedskalning med Nuke Resize-processorn i simulatorbygge och enhetstester.
- Resize-processorer har därefter lagts till i Upptäck, startsidans samlingsvy, egna listor och premiärkalender. De första CI-körningarna misslyckades eftersom de berörda filerna saknade explicit `import Nuke`; importen är nu tillagd. Den korrigerade CI-körningen för kalendern och senare ändringar inväntas.
- Samma nedskalning har även lagts till för startsidans hero/affischer samt detaljsidans bakgrund, affisch, rollporträtt, avsnittsbilder och relaterade affischer. Dessa ändringar är ännu inte verifierade av CI.
- Egna listor grupperar nu medlemskap per list-ID en gång per vyuppdatering i stället för att filtrera hela medlemslistan separat för varje lista.
- Ingen slutsats om verklig enhetsprestanda får dras från simulatorbygget. Test på fysisk iPhone krävs fortfarande för att bedöma scrollning, minnestryck och omslagens laddningstid.


## Bildhämtning vid snabb scrollning – 2026-12-02

- NukeUI 12.8:s källkod har verifierats: `LazyImage` avbryter som standard en pågående bildhämtning när vyn försvinner ur hierarkin (`onDisappear(.cancel)`).
- För affischer i biblioteket och Upptäck har beteendet ändrats till `onDisappear(.lowerPriority)`. En bildförfrågan som lämnar skärmen får därmed mycket låg prioritet i stället för att avbrytas direkt, vilket kan minska avbrutna och omstartade hämtningar vid snabb scrollning.
- Ändringen är avgränsad till de två mest affischtäta listvyerna. Den behöver CI-verifieras och därefter mätas på fysisk iPhone; den kan öka antalet samtidiga lågprioriterade förfrågningar och betraktas inte som bevisad prestandaförbättring ännu.
- Kodcommits: 98363201, 49984a6b.


## Bildhämtning och rättvis omslagsreparation – 2026-12-02

- CI passerade simulatorbygge och enhetstester för de senaste bildhämtningarna i commits `9a452480`, `acc2af1c`, `98363201`, `49984a6b` och `7ee20af3` (runs `46876402407`, `46876422160`, `46876693779`, `46876703566` och `46876730257`). Detta är inte fysisk enhetstestning.
- Omslagsreparationen returnerar nu stabila ID:n för poster vars TMDB-hämtning misslyckades och kan exkludera dessa från nästa begränsade batch.
- Biblioteket sparar tillfälligt misslyckade ID:n lokalt och hoppar över dem vid kommande biblioteksbesök, så att andra saknade omslag får möjlighet att repareras. När inga ej tidigare försökta poster återstår nollställs listan, så att misslyckade poster kan provas igen vid en senare omgång.
- Reparationen är fortsatt begränsad till högst 24 poster per biblioteksbesök och en batch per besök. Ingen fullständig bakgrundsskanning startas.
- Kodcommits: `7be2f33f`, `cd8a4918`. CI-verifiering inväntas. Ingen IPA har byggts och fysisk iPhone-testning återstår.


### Korrigering av omslagsreparationens service-wrapper – 2026-12-02

- Den första CI-körningen för dokumentationscommiten `2417bd17` misslyckades eftersom dokumentationsändringen utlöstes samtidigt som den nya service-signaturen ännu inte hade vidarekopplats genom den statiska wrappern. Kompilatorn rapporterade extra argument och saknat progress-argument i `LibraryView.swift`.
- Wrappern vidarebefordrar nu både `excludingStableIDs` och den utökade resultattypen. Radbrytningstecknet i den lokala listan över uppskjutna ID:n har också korrigerats.
- Korrigerande commits: `c218abb6`, `e405b51e`. CI-körningar `46886322280` och `46886343725` inväntas.


## Rättvis omslagsreparation – verifierad 2026-12-03

- CI för commit `5fed8eab` passerade både simulatorbygge och enhetstester (run `47050356490`).
- Resultatet från metadatahämtningen skiljer nu mellan nätverksfel och lyckad TMDB-respons utan affisch. Båda typerna av poster skjuts upp från nästa batch, men annan metadata från en lyckad respons sparas fortfarande.
- Biblioteket använder samma `deferredStableIDs`-fält som service-resultatet och sparar dessa ID:n lokalt för att låta andra poster få plats i efterföljande batchar.
- Korrigerande kodcommit: `5fed8eab`. Föregående två commits `557c2e9e` och `e5cb6c91` innehöll en kvarvarande gammal tuple-referens och misslyckades därför i CI; den är korrigerad i `5fed8eab`.
- Verifieringen gäller simulatorbygge och enhetstester. Ingen fysisk iPhone-mätning eller IPA-testning har genomförts.


## Bibliotek – avlastad hämtning av avsnittshistorik 2026-12-03

- Biblioteket använder avsnittshistoriken enbart för att räkna unika sedda avsnitt per serie. Tidsordningen används inte i den beräkningen.
- SwiftData-frågan för `EpisodeWatchEvent` hämtar därför historiken utan onödig sortering på `watchedAt`. Det undviker att sortera hela historiktabellen innan den aggregeras.
- Kodcommit: `70ae5723`. CI-verifiering inväntas; effekten på verklig laddningstid och scrollning måste mätas på fysisk iPhone.


## Startsida och detaljvyer – 2026-12-05

- Startsidan reserverar en fast hero-yta medan TMDB:s trendtitlar hämtas. Laddningsskelettet har samma höjd som hero-korten och introtexten visas först när hämtningen är klar utan att ge några titlar. Avsikten är att förhindra att startsidans innehåll flyttas när den riktiga hero-karusellen kommer in.
- Up Next visar endast serier med statusen bevakas och ett identifierat nästa osedda avsnitt. Fortsätt titta visar endast titlar med statusen tittar på; samma serie ska inte ligga i båda hyllorna.
- TV-avsnitt och Up Next har flyttats upp på detaljsidan, direkt efter den personliga recensionen. Personliga/importerade betyg och TMDB-recensioner ligger också högre än tidigare.
- Detaljsidan visar TMDB-betyg och röstunderlag, genrer, speltid/avsnittslängd, säsongs- och avsnittsantal samt premiärdatum. IMDb- och Rotten Tomatoes-betyg har inte fabricerats eller lagts till utan godkänd datakälla.
- Egna samlingar visar direkt om titeln redan finns i respektive lista och tillåter borttagning från detaljsidan.
- Senaste verifierade kodcommit: `e711fc73`. GitHub Actions run `47542234975` passerade simulatorbygge, enhetstester, arkivering och paketering av unsigned IPA.
- Hero-förbättringen ingår i samma verifierade IPA. Den tidigare skärminspelningen visade ett skifte från introtext till hero-karusell efter laddning; fysisk iPhone-testning av den nya reserverade layouten återstår.
- PR #2 är fortsatt draft och inte mergad. Ingen ändring har förts in i main.


## Startsida – reserverad yta för personliga rekommendationer 2026-12-05

- Sektionen ”Utvalt för dig” visar nu affischformade skelettkort direkt när biblioteket innehåller favoriter eller personliga betyg på minst 8 och TMDB är konfigurerat. Den väntar inte på att `.task` ska hinna sätta laddningsflaggan innan sektionen får sin layout.
- Laddningsytan använder samma kortbredd och affischhöjd som den färdiga posterkarusellen i stället för en liten fristående spinner. Syftet är att minska vertikala layoutskiften längre ned på startsidan.
- Ändringen är kodad i commit `a9a0d440`. Simulatorbygge, enhetstester och fysisk iPhone-prestanda är ännu inte verifierade för denna commit.

### Rekommendationshyllan – stabilt första laddningsläge 2026-12-05

- Första laddningen skiljer nu mellan ”inte färdigladdat” och ”färdigladdat utan träffar”. Skelettkorten ligger kvar tills den första rekommendationshämtningen har avslutats, så att tomlägestexten inte visas tillfälligt innan `.task` har startat.
- Flaggan sätts även när TMDB saknar konfiguration eller biblioteket saknar rekommendationsunderlag, så att laddningsläget inte blir permanent i dessa fall.
- Kodcommit: `e566dd5e`.
- Simulatorbygget och enhetstesterna körs i GitHub Actions run `47545539032`; slutresultat och IPA-paketering inväntas.
- Ändringen är inte testad på fysisk iPhone.

### Rekommendationshyllan – verifierad byggversion 2026-12-05

- Commit `32cc31b3` passerade GitHub Actions run `47545099816`: simulatorbygge, enhetstester, arkivering och paketering av unsigned IPA.
- Artefakt `Watchlist-unsigned-IPA` skapades som artifact `15944005130` och ZIP-innehållet verifierades lokalt.
- Denna byggversion innehåller skelettkortens laddningsläge och tomlägesvisningen från `32cc31b3`, men inte den senare timingkorrigeringen i `e566dd5e`.
- Korrigeringen i `e566dd5e` har en separat CI-körning `47545539032`; slutresultat inväntas.
- IPA:n är osignerad. FlareStore-signering och fysisk iPhone-testning återstår.

### Samlad testbyggnad – 2026-12-05

- Senaste kodcommit: `e566dd5e88a1daf0352009ef97f140bf5ab67784`.
- GitHub Actions run `47545539032` (run 948) är godkänd: simulatorbygge, enhetstester, arkivering och unsigned IPA-paketering.
- Artefakt `15943507826` har laddats ned och ZIP-innehållet verifierats: `Watchlist-unsigned.ipa`.
- Den här byggningen innehåller detaljsidans befintliga förbättringar samt startsidans hero- och rekommendationsladdningsfixar.
- IPA:n är osignerad. Signering via FlareStore och fysisk iPhone-testning återstår.
- PR #2 är fortsatt öppen som utkast och har inte mergats.

### Fullständig visuell omarbetning av detaljsidan – 2026-12-05

- Commit `986f796e`: detaljhuvudet byggdes om till en bred, cinematiskt beskuren backdrop med tydligare titeltypografi, metadata och överlappande poster-/faktadel under bilden.
- Commit `1e7ee785`: betyg och fakta byggdes om till en större TMDB-betygspanel med visuell skala och separat faktakolumn. Rollistan flyttades upp direkt efter faktadelen.
- Commit `aa667bc4`: tog bort en dubbel task-modifierare så titelmetadata bara initieras från vyns befintliga laddningspunkt.
- Denna omarbetning ändrar detaljsidans visuella hierarki och layout, inte bara informationsfältens placering.
- GitHub Actions run `47548753657` (run 954) har köats för simulatorbygge, enhetstester och unsigned IPA. Resultat inväntas.
- Fysisk iPhone-granskning krävs fortfarande innan detaljsidan kan godkännas visuellt.


### Detaljhero – korrigerad affischstorlek 2026-12-05

- Kodgranskningen hittade att den återanvända affiskvyn hade en intern storlek på 126 × 188 punkter trots att detaljheron reserverar 94 × 141 punkter. Det kunde ge en affisch som stack utanför den avsedda ytan.
- Affischens faktiska bildyta, platshållare och Nuke-nedskalning är nu anpassade till 94 × 141 punkter.
- Kodcommit: `9d2f9cff`.
- GitHub Actions run `47548753657` (run 954) har passerat checkout, Xcode-val och projektgenerering och arbetar med simulatorbygget. Enhetstester, arkivering och IPA-paketering återstår.
- En separat PR-körning för commit `f44c2df` har skapats men står i kö. Den nya storlekskorrigeringen har ännu ingen redovisad CI-körning.
- Ingen fysisk iPhone-testning är genomförd. PR #2 är fortsatt draft och inte mergad.


### Detaljsidan – återkoppling från iPhone och andra designpasset 2026-12-05

- Skärmbilder från fysisk iPhone visade att rollista, TMDB-recensioner, trailers och liknande titlar inte syntes. Rotorsaken var att vissa sektioner var villkorligt dolda innan deras `.task`-hämtning kunde starta. Sektionerna renderar nu laddningsläge först och går därefter över till innehåll, tomläge eller felmeddelande. Felvägar markerar också hämtningen som avslutad så att laddningsindikatorer inte fastnar.
- Biblioteksstatusens hela rad är nu en menyöppnare, inte bara ellipsknappen. Statusval och borttagning från biblioteket finns kvar i samma meny.
- Det personliga betyget använder nu en grafisk tiostegs-stapel i stället för en rad med sifferknappar. Varje stapel är fortfarande individuellt valbar och har tillgänglighetsetikett med exakt betyg.
- Detaljsidan och personliga omdömen har fått en separat midnattsblå/skiffergrå palett med ljus stålblå accent. Övriga delar av appen påverkas inte av denna detaljvyspalett.
- Hero-bildens höjd har justerats från 390 till 340 punkter för att ge en mindre aggressiv beskärning och bättre balans mellan bild och innehåll.
- Kodcommits: `0b15d4de`, `66ee1f03`, `3f7595b7`, `01c0aa25`, `4e0a4e7c`, `af2ddd88`.
- GitHub Actions run `47554334595` har startats för den senaste samlade ändringen; simulatorbygge, tester och IPA-paketering inväntar resultat.
- Fysisk iPhone-verifiering av den nya färgsättningen och de grafiska kontrollerna återstår.


### Detaljsidan – premiumupplevelse och redaktionell riktning 2026-12-05

**Produktmål:** Detaljsidan ska kännas välkomnande och levande redan vid första intrycket. Den ska upplevas som en filmupplevelse och ett personligt filmbibliotek, inte som en metadataformulärvy.

**Referensstudie:** MUBI:s redaktionella presentation och filmcentrerade typografi, Apple TV:s stora bildspråk och tydliga primärhandlingar samt Letterboxds personliga betygs- och recensionskultur. Mobbin används som mönsterreferens för detaljskärmar i etablerade streamingappar. Referenserna ska inspirera interaktionsprinciper och hierarki, inte kopieras visuellt.

**Låst visuell riktning för nästa designpass:**
- Färg: djup midnattsblå bas, skiffer-/grafitgrå kort, ljusare dimblå/stålblå ytor och återhållsam isblå accent. Orange ska inte längre vara detaljsidans dominerande accent.
- Hero: filmen ska vara huvudpersonen. Använd en mer genomarbetad bildkomposition med kontrollerad beskärning, mjuk färgtoning, tydlig titel, kort redaktionell introduktion och tydliga primär-/sekundärhandlingar. Undvik att affisch, fakta och titel konkurrerar om samma yta.
- Välkomnande känsla: mer luft, mjukare övergång mellan hero och innehåll, subtila djup-/ljuseffekter och tydliga sektionstitlar. Undvik en lång rad likadana kort.
- Innehållsordning: först titelns identitet och handlingar, därefter betyg/fakta, rollista och trailer; sedan personliga omdömen, streamingalternativ, recensioner och liknande titlar. TV-serier får en tydlig egen avsnitts-/säsongsupplevelse.
- Personligt betyg ska vara visuellt och interaktivt. Biblioteksstatus ska vara en stor, tydlig och helt klickbar handling.
- Rollista, trailers, recensioner och liknande titlar ska ha konsekventa laddnings-, innehålls-, tom- och fellägen; sektioner får inte försvinna för att en begäran ännu inte har startat.

**Kvalitetskriterium:** Den första skärmen ska kännas färdig och inbjudande utan att användaren behöver scrolla för att förstå vilken film/serie det är eller vad nästa naturliga handling är. Hela sidan ska ha en sammanhängande visuell rytm och tydlig typografisk hierarki.

Detta är produktens designriktning för nästa genomgripande detaljsidepass. Den ersätter inte fysisk iPhone-granskning; designen ska verifieras i faktisk enhetsstorlek innan den godkänns.


### Premium hero och förfinad blågråskala – 2026-12-05

- Detaljpaletten har ljusats upp och fått större djup: mörkare men mindre kolsvart marinblå bakgrund, tydligare skiffergrå ytor, ljusare paneler och en mer synlig dimblå accent. Ändringen gäller detaljvyn och dess personliga omdömesdel.
- Hero-kompositionen har fått mer vertikalt utrymme (390 punkter), en mer nyanserad marinblå bildtoning och en liten redaktionell introduktionsetikett ovanför titeln. Titel och bild ska kännas som en välkomnande öppning, inte som en metadata-overlay.
- Kodcommits: b459b780 (palett) och 77bae32d (hero).
- GitHub Actions run 47557239063 (run 967) är skapad och står i kö. Simulatorbygge, tester, arkivering och IPA-paketering är ännu inte verifierade för dessa ändringar.
- Nästa granskningspunkt är faktisk iPhone-layout: kontrollera att den högre heron inte trycker ned viktiga handlingar för långt och att texten alltid har tillräcklig kontrast mot varierande backdrop-bilder.


## Kalendergenväg – 2026-12-06

- Startsidesknappen "Kalender" i sektionen "Snart premiär" är större och tydligare med orange accentyta.
- Knappen öppnar nu Premiärkalendern direkt via navigation från Hem, i stället för att växla till More.
- Ändringen ska verifieras i simulatorbygge och enhetstester innan nästa IPA.
