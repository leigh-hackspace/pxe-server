#!/usr/bin/env -S deno run --allow-net

/**
 * DHCP Server Query Tool
 * Sends DHCP DISCOVER and displays server responses
 */

interface DHCPOption {
  code: number;
  length: number;
  data: Uint8Array;
}

interface DHCPPacket {
  op: number;
  htype: number;
  hlen: number;
  hops: number;
  xid: number;
  secs: number;
  flags: number;
  ciaddr: string;
  yiaddr: string;
  siaddr: string;
  giaddr: string;
  chaddr: string;
  sname: string;
  file: string;
  options: DHCPOption[];
}

// DHCP Message Types
const DHCP_DISCOVER = 1;
const DHCP_OFFER = 2;

// Common DHCP Option Codes
const OPTION_SUBNET_MASK = 1;
const OPTION_ROUTER = 3;
const OPTION_DNS = 6;
const OPTION_HOSTNAME = 12;
const OPTION_DOMAIN = 15;
const OPTION_BROADCAST = 28;
const OPTION_REQUESTED_IP = 50;
const OPTION_LEASE_TIME = 51;
const OPTION_MSG_TYPE = 53;
const OPTION_SERVER_ID = 54;
const OPTION_PARAM_LIST = 55;
const OPTION_RENEWAL_TIME = 58;
const OPTION_REBINDING_TIME = 59;

function generateXID(): number {
  return Math.floor(Math.random() * 0xFFFFFFFF);
}

function getMacAddress(): Uint8Array {
  // Generate a random MAC address for testing
  const mac = new Uint8Array(6);
  crypto.getRandomValues(mac);
  mac[0] = (mac[0] & 0xFE) | 0x02; // Set locally administered bit
  return mac;
}

function ipToBytes(ip: string): Uint8Array {
  return new Uint8Array(ip.split('.').map(n => parseInt(n)));
}

function bytesToIp(bytes: Uint8Array): string {
  return Array.from(bytes).join('.');
}

function macToString(mac: Uint8Array): string {
  return Array.from(mac).map(b => b.toString(16).padStart(2, '0')).join(':');
}

function createDHCPDiscover(xid: number, mac: Uint8Array): Uint8Array {
  const packet = new Uint8Array(300);
  let offset = 0;

  // BOOTP header
  packet[offset++] = 1; // op: BOOTREQUEST
  packet[offset++] = 1; // htype: Ethernet
  packet[offset++] = 6; // hlen: MAC address length
  packet[offset++] = 0; // hops

  // Transaction ID
  packet[offset++] = (xid >> 24) & 0xFF;
  packet[offset++] = (xid >> 16) & 0xFF;
  packet[offset++] = (xid >> 8) & 0xFF;
  packet[offset++] = xid & 0xFF;

  // secs and flags
  offset += 4;

  // ciaddr, yiaddr, siaddr, giaddr (all zeros)
  offset += 16;

  // chaddr (client MAC address)
  packet.set(mac, offset);
  offset += 16;

  // sname and file (zeros)
  offset += 192;

  // Magic cookie
  packet[offset++] = 99;
  packet[offset++] = 130;
  packet[offset++] = 83;
  packet[offset++] = 99;

  // DHCP Message Type Option (DISCOVER)
  packet[offset++] = OPTION_MSG_TYPE;
  packet[offset++] = 1;
  packet[offset++] = DHCP_DISCOVER;

  // Parameter Request List
  packet[offset++] = OPTION_PARAM_LIST;
  packet[offset++] = 6;
  packet[offset++] = OPTION_SUBNET_MASK;
  packet[offset++] = OPTION_ROUTER;
  packet[offset++] = OPTION_DNS;
  packet[offset++] = OPTION_DOMAIN;
  packet[offset++] = OPTION_BROADCAST;
  packet[offset++] = OPTION_LEASE_TIME;

  // End Option
  packet[offset++] = 255;

  return packet.slice(0, offset);
}

function parseDHCPPacket(data: Uint8Array): DHCPPacket | null {
  if (data.length < 240) return null;

  let offset = 0;

  const packet: DHCPPacket = {
    op: data[offset++],
    htype: data[offset++],
    hlen: data[offset++],
    hops: data[offset++],
    xid: (data[offset++] << 24) | (data[offset++] << 16) | 
         (data[offset++] << 8) | data[offset++],
    secs: (data[offset++] << 8) | data[offset++],
    flags: (data[offset++] << 8) | data[offset++],
    ciaddr: bytesToIp(data.slice(offset, offset + 4)),
    yiaddr: bytesToIp(data.slice(offset + 4, offset + 8)),
    siaddr: bytesToIp(data.slice(offset + 8, offset + 12)),
    giaddr: bytesToIp(data.slice(offset + 12, offset + 16)),
    chaddr: macToString(data.slice(offset + 16, offset + 22)),
    sname: new TextDecoder().decode(data.slice(offset + 24, offset + 88)).replace(/\0.*$/, ''),
    file: new TextDecoder().decode(data.slice(offset + 88, offset + 216)).replace(/\0.*$/, ''),
    options: []
  };

  offset += 216;

  // Check magic cookie
  if (data[offset] !== 99 || data[offset + 1] !== 130 || 
      data[offset + 2] !== 83 || data[offset + 3] !== 99) {
    return null;
  }
  offset += 4;

  // Parse options
  while (offset < data.length) {
    const code = data[offset++];
    if (code === 255) break; // End option
    if (code === 0) continue; // Pad option

    const length = data[offset++];
    const optData = data.slice(offset, offset + length);
    packet.options.push({ code, length, data: optData });
    offset += length;
  }

  return packet;
}

function getOptionName(code: number): string {
  const names: Record<number, string> = {
    1: "Subnet Mask",
    3: "Router",
    6: "DNS Server",
    12: "Hostname",
    15: "Domain Name",
    28: "Broadcast Address",
    51: "Lease Time",
    53: "DHCP Message Type",
    54: "DHCP Server ID",
    58: "Renewal Time",
    59: "Rebinding Time"
  };
  return names[code] || `Option ${code}`;
}

function formatOptionValue(code: number, data: Uint8Array): string {
  switch (code) {
    case OPTION_SUBNET_MASK:
    case OPTION_ROUTER:
    case OPTION_BROADCAST:
    case OPTION_SERVER_ID:
      return bytesToIp(data);
    case OPTION_DNS:
      const dnsServers = [];
      for (let i = 0; i < data.length; i += 4) {
        dnsServers.push(bytesToIp(data.slice(i, i + 4)));
      }
      return dnsServers.join(', ');
    case OPTION_LEASE_TIME:
    case OPTION_RENEWAL_TIME:
    case OPTION_REBINDING_TIME:
      const seconds = (data[0] << 24) | (data[1] << 16) | (data[2] << 8) | data[3];
      return `${seconds} seconds (${Math.floor(seconds / 3600)} hours)`;
    case OPTION_MSG_TYPE:
      const types = ['', 'DISCOVER', 'OFFER', 'REQUEST', 'DECLINE', 'ACK', 'NAK', 'RELEASE', 'INFORM'];
      return types[data[0]] || `Unknown (${data[0]})`;
    case OPTION_HOSTNAME:
    case OPTION_DOMAIN:
      return new TextDecoder().decode(data);
    default:
      return Array.from(data).map(b => b.toString(16).padStart(2, '0')).join(' ');
  }
}

async function queryDHCPServer(serverIP: string = "255.255.255.255", timeout: number = 5000): Promise<void> {
  const xid = generateXID();
  const mac = getMacAddress();
  
  console.log("🔍 DHCP Query Tool");
  console.log("==================\n");
  console.log(`Transaction ID: 0x${xid.toString(16).padStart(8, '0')}`);
  console.log(`Client MAC: ${macToString(mac)}`);
  console.log(`Server: ${serverIP}`);
  console.log(`Timeout: ${timeout}ms\n`);

  const listener = Deno.listenDatagram({
    port: 68,
    transport: "udp",
    hostname: "0.0.0.0"
  });

  const sender = Deno.listenDatagram({
    port: 0,
    transport: "udp"
  });

  try {
    // Send DHCP DISCOVER
    const discoverPacket = createDHCPDiscover(xid, mac);
    console.log("📤 Sending DHCP DISCOVER...\n");
    
    await sender.send(discoverPacket, {
      transport: "udp",
      hostname: serverIP,
      port: 67
    });

    // Wait for response with timeout
    const timeoutPromise = new Promise<never>((_, reject) => 
      setTimeout(() => reject(new Error("Timeout")), timeout)
    );

    const responsePromise = (async () => {
      while (true) {
        const [data, addr] = await listener.receive();
        const packet = parseDHCPPacket(data);
        
        if (packet && packet.xid === xid) {
          console.log(`📥 Received response from ${addr.hostname}:${addr.port}\n`);
          console.log("DHCP OFFER Details:");
          console.log("===================");
          console.log(`Your IP Address: ${packet.yiaddr}`);
          console.log(`Server IP Address: ${packet.siaddr}`);
          console.log(`Gateway IP Address: ${packet.giaddr}`);
          
          if (packet.sname) console.log(`Server Name: ${packet.sname}`);
          if (packet.file) console.log(`Boot File: ${packet.file}`);
          
          console.log("\nDHCP Options:");
          console.log("=============");
          
          for (const option of packet.options) {
            const name = getOptionName(option.code);
            const value = formatOptionValue(option.code, option.data);
            console.log(`${name}: ${value}`);
          }
          
          return;
        }
      }
    })();

    await Promise.race([responsePromise, timeoutPromise]);
    console.log("\n✅ Query completed successfully!");
    
  } catch (error) {
    if (error instanceof Error && error.message === "Timeout") {
      console.error("\n❌ Timeout: No response from DHCP server");
      console.error("   Make sure:");
      console.error("   - A DHCP server is running on the network");
      console.error("   - You have permission to bind to port 68 (may need sudo/admin)");
      console.error("   - Your firewall allows DHCP traffic");
    } else {
      console.error(`\n❌ Error: ${error}`);
    }
  } finally {
    listener.close();
    sender.close();
  }
}

// Parse command line arguments
const args = Deno.args;
const serverIP = args[0] || "255.255.255.255";
const timeout = args[1] ? parseInt(args[1]) : 5000;

await queryDHCPServer(serverIP, timeout);
