# Generates small placeholder PDFs for the demo document library (no copyrighted content).
import os
docs = {
 'sinumerik_diagnostics': ('SINUMERIK diagnostics manual (DEMO)', ['Alarm 207016: encoder supply fault (placeholder)', 'Alarm 25000: hardware fault active encoder (placeholder)', 'Check DRIVE-CLiQ cables and connectors', 'Check 24 V supply to the Sensor Module']),
 'grinder_operator': ('Grinder operator manual (DEMO)', ['Start-up sequence (placeholder)', 'Wheel dressing cycle', 'Coolant system checks', 'Daily lubrication points']),
 'edm_operator': ('EDM operator guide (DEMO)', ['Ceramic guide replacement (placeholder)', 'Electrode change', 'Dielectric level check', 'Alarm reset procedure']),
 'gantry_manual': ('Gantry robot manual (DEMO)', ['Axis homing (placeholder)', 'Gripper change', 'Safety fence interlocks', 'Brake test']),
 'cell_drawings': ('Cell electrical drawings (DEMO)', ['Sheet 1: main isolator Q1 (placeholder)', 'Sheet 2: 24 V distribution', 'Sheet 3: safety relay K10', 'Sheet 4: robot interface']),
 'mitutoyo_cmm': ('Mitutoyo CMM quick guide (DEMO)', ['Probe calibration (placeholder)', 'Air supply 0.4 MPa check', 'Temperature compensation', 'Homing the machine']),
 'cnc_grinder': ('CNC grinder manual (DEMO)', ['Wheel change (placeholder)', 'Spindle warm-up', 'Coolant filter change', 'Hydraulic unit checks']),
 'fanuc_alarms': ('FANUC alarm list (DEMO)', ['SRVO-062 BZAL alarm: battery (placeholder)', 'SRVO-068 DTERR alarm', 'Replace pulse-coder batteries with power ON', 'Master the robot after battery loss']),
 'laser_safety': ('Laser safety rules (DEMO)', ['Laser controlled area (placeholder)', 'Authorised persons only', 'Eyewear rating check', 'Interlock test']),
 'cell_overview': ('Cell overview (DEMO)', ['Cell layout (placeholder)', 'Master PC restart', 'Pallet station states', 'FMS alarm handling']),
}
def esc(s): return s.replace('\\','\\\\').replace('(','\\(').replace(')','\\)')
def pdf(title, lines, pages=6):
    objs=[]
    objs.append('<< /Type /Catalog /Pages 2 0 R >>')
    kids=' '.join(f'{4+2*i} 0 R' for i in range(pages))
    objs.append(f'<< /Type /Pages /Kids [{kids}] /Count {pages} >>')
    objs.append('<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica /Encoding /WinAnsiEncoding >>')
    for p in range(pages):
        t=[f'BT /F1 22 Tf 50 780 Td ({esc(title)}) Tj ET', 'BT /F1 11 Tf 50 755 Td (DEMO DOCUMENT - placeholder content for the Fix-it prototype, not a real manual) Tj ET',
           f'BT /F1 16 Tf 50 710 Td (Section {p+1}: {esc(lines[p%len(lines)])}) Tj ET']
        y=680
        for k in range(14):
            t.append(f'BT /F1 11 Tf 50 {y} Td ({esc(lines[(p+k)%len(lines)])} - step {k+1}) Tj ET'); y-=22
        t.append(f'BT /F1 10 Tf 270 40 Td (Page {p+1} of {pages}) Tj ET')
        s='\n'.join(t)
        objs.append(f'<< /Type /Page /Parent 2 0 R /MediaBox [0 0 595 842] /Resources << /Font << /F1 3 0 R >> >> /Contents {5+2*p} 0 R >>')
        objs.append(f'<< /Length {len(s.encode("latin-1"))} >>\nstream\n{s}\nendstream')
    out=b'%PDF-1.4\n'; offs=[]
    for i,o in enumerate(objs):
        offs.append(len(out)); out+=f'{i+1} 0 obj\n{o}\nendobj\n'.encode('latin-1')
    x=len(out)
    out+=f'xref\n0 {len(objs)+1}\n0000000000 65535 f \n'.encode()+b''.join(f'{o:010d} 00000 n \n'.encode() for o in offs)
    out+=f'trailer\n<< /Size {len(objs)+1} /Root 1 0 R >>\nstartxref\n{x}\n%%EOF\n'.encode()
    return out
for k,(t,l) in docs.items():
    open(f'assets/docs/{k}.pdf','wb').write(pdf(t,l))
