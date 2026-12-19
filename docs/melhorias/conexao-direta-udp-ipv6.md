# Conexão direta por UDP e IPv6 (lado cliente)

**Status:** implementada em dezembro de 2026, junto com a mudança no QuinyxDesk-Server.
**Documento completo:** `docs/melhorias/conexao-direta-udp-ipv6.md` no repositório
QuinyxDesk-Server, que também traz o diagnóstico de conexão e as demais melhorias
(`docs/melhorias/README.md`).

## O que mudou aqui

`enable-udp-punch` e `enable-ipv6-punch` passam a ter padrão `Y`
(`baked_default_local_settings` em [libs/hbb_common/src/config.rs](../../libs/hbb_common/src/config.rs)).

Sem isso, com servidor próprio, `get_local_option` ([src/common.rs](../../src/common.rs)) devolve
`N` para as duas opções, porque o hbbs oficial descarta os campos delas. O QuinyxDesk-Server agora
repassa esses campos, então quem controla passa a oferecer UDP (KCP) e IPv6 além do TCP hole
punch, antes de cair no relay.

As opções continuam em "Conexão direta (P2P)" nas configurações do desktop e do Android. Quem
desligar grava `N` e volta ao comportamento anterior. WebRTC continua desligado: o hbbs ainda não
faz troca de chaves no TCP, e com WebRTC ligado a rodada que leva a oferta ficaria até 18 s
(`READ_TIMEOUT`) esperando por ela.

## Implantação

Publicar o hbbs novo antes de distribuir este cliente. A ordem inversa não quebra nada: com o hbbs
antigo os campos são descartados, e a rodada UDP espera 400 ms (ou metade do RTT, se ele passar de
100 ms) pela resposta do teste de NAT, enquanto a rodada TCP paralela segue.

## Compatibilidade com versões antigas

Nenhuma versão deixa de conectar com o servidor novo. O ganho depende de quem é controlado:

| Quem controla | PC controlado | Resultado |
|---|---|---|
| App 1.0.0, ou 1.1.0 sem estes padrões | Qualquer | Igual a antes: TCP direto ou relay. |
| App com estes padrões | App 1.1.0 (base RustDesk 1.5.1) | UDP e IPv6 diretos antes do relay. |
| App com estes padrões | App 1.0.0 (base RustDesk 1.4.8) | Igual a antes. O UDP punch da 1.4.8 não confirma a sonda da 1.5.1, então essas tentativas falham em até 3 s e a rodada TCP paralela segue. |

Estes padrões entraram sem mudar o número da versão (1.1.0); vale subir a versão no próximo build.
Atualizar primeiro os PCs que são acessados. Detalhes no documento do QuinyxDesk-Server.

## Como conferir no log de quem controla

- `#1 UDP+TCP+IPv6 punch attempt ...`: os transportes oferecidos. Sem `UDP`, o teste de NAT via
  UDP não teve resposta (porta 21116/UDP bloqueada ou hbbs antigo). Sem `IPv6`, a máquina não tem
  IPv6 global.
- `... used to establish UDP connection` (ou `IPv6`, `TCP`, `Relay`): o transporte que venceu.
